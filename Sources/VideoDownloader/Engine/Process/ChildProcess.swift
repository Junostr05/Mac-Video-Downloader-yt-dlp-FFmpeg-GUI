import Foundation
import Synchronization

struct OutputLine: Sendable, Equatable {
    enum Source: Sendable { case stdout, stderr }
    var source: Source
    var text: String
}

final class ChildProcess: Sendable {
    private struct State: Sendable {
        var pid: pid_t = 0
        var cancelled = false
        var status: Int32?
        var waiters: [CheckedContinuation<Int32, Never>] = []
    }

    let output: AsyncStream<OutputLine>
    private let continuation: AsyncStream<OutputLine>.Continuation
    private let state = Mutex(State())
    private let executable: URL
    private let arguments: [String]
    private let environment: [String: String]

    init(executable: URL, arguments: [String], environment: [String: String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        (output, continuation) = AsyncStream.makeStream(of: OutputLine.self)
    }

    func start() throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        if state.withLock({ $0.cancelled }) {
            finish(status: SIGTERM)
            throw CancellationError()
        }
        let group = DispatchGroup()
        let exitStatus = Mutex<Int32>(-1)
        group.enter()
        process.terminationHandler = { finished in
            exitStatus.withLock { $0 = finished.terminationStatus }
            group.leave()
        }
        do { try process.run() } catch {
            process.terminationHandler = nil
            group.leave()
            finish(status: -1)
            throw error
        }
        let pid = process.processIdentifier
        let cancelledMeanwhile = state.withLock { s in
            s.pid = pid
            return s.cancelled
        }
        if cancelledMeanwhile { signalGroup(pid) }

        read(outPipe.fileHandleForReading, as: .stdout, group: group)
        read(errPipe.fileHandleForReading, as: .stderr, group: group)
        group.notify(queue: .global(qos: .userInitiated)) { [self] in
            finish(status: exitStatus.withLock { $0 })
        }
    }

    private func read(_ handle: FileHandle, as source: OutputLine.Source, group: DispatchGroup) {
        group.enter()
        Thread.detachNewThread { [continuation] in
            var splitter = LineSplitter()
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                for line in splitter.feed(data) {
                    continuation.yield(OutputLine(source: source, text: line))
                }
            }
            if let rest = splitter.flush() {
                continuation.yield(OutputLine(source: source, text: rest))
            }
            try? handle.close()
            group.leave()
        }
    }

    private func finish(status: Int32) {
        let waiters = state.withLock { s -> [CheckedContinuation<Int32, Never>] in
            s.status = status
            s.pid = 0
            defer { s.waiters = [] }
            return s.waiters
        }
        continuation.finish()
        waiters.forEach { $0.resume(returning: status) }
    }

    func wait() async -> Int32 {
        await withCheckedContinuation { waiter in
            let done = state.withLock { s -> Int32? in
                if let status = s.status { return status }
                s.waiters.append(waiter)
                return nil
            }
            if let done { waiter.resume(returning: done) }
        }
    }

    func terminate() {
        let pid = state.withLock { s in
            s.cancelled = true
            return s.pid
        }
        if pid > 0 { signalGroup(pid) }
    }

    private func signalGroup(_ pid: pid_t) {
        kill(-pid, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [self] in
            if state.withLock({ $0.pid }) == pid { kill(-pid, SIGKILL) }
        }
    }
}

struct LineSplitter {
    private var buffer = Data()

    mutating func feed(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        var start = buffer.startIndex
        for index in buffer.indices where buffer[index] == 0x0A || buffer[index] == 0x0D {
            if index > start { lines.append(String(decoding: buffer[start..<index], as: UTF8.self)) }
            start = buffer.index(after: index)
        }
        buffer = Data(buffer[start...])
        return lines
    }

    mutating func flush() -> String? {
        defer { buffer = Data() }
        return buffer.isEmpty ? nil : String(decoding: buffer, as: UTF8.self)
    }
}

enum ProcessRunner {
    struct Result: Sendable {
        var status: Int32
        var stdout: String
        var stderr: String
    }

    static func capture(_ executable: URL, _ arguments: [String],
                        environment: [String: String] = [:]) async throws -> Result {
        let child = ChildProcess(executable: executable, arguments: arguments, environment: environment)
        return try await withTaskCancellationHandler {
            try child.start()
            var out: [String] = [], err: [String] = []
            for await line in child.output {
                if line.source == .stdout { out.append(line.text) } else { err.append(line.text) }
            }
            let status = await child.wait()
            try Task.checkCancellation()
            return Result(status: status,
                          stdout: out.joined(separator: "\n"),
                          stderr: err.joined(separator: "\n"))
        } onCancel: {
            child.terminate()
        }
    }
}
