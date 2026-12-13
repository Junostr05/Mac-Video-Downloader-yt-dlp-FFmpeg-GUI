import Foundation
import Observation

/// Staged files plus the conversion queue.
@Observable @MainActor
final class ConvertQueue {
    private(set) var staged: [StagedFile] = []
    private(set) var jobs: [ConvertJob] = []
    private(set) var isPaused = false

    var maxConcurrent: Int {
        didSet {
            defaults.set(maxConcurrent, forKey: "Convert.parallel")
            pump()
        }
    }

    @ObservationIgnored var onJobEnded: @MainActor (ConvertJob) -> Void = { _ in }
    @ObservationIgnored private var running: [UUID: Task<Void, Never>] = [:]
    /// Output paths claimed by running jobs, so two jobs never write the same file.
    @ObservationIgnored private var reserved: Set<String> = []
    /// Half-written files of running jobs, removed if the app quits mid-way.
    @ObservationIgnored private var temporaries: Set<URL> = []
    @ObservationIgnored private let tools: ToolManager
    @ObservationIgnored private let defaults: UserDefaults

    init(tools: ToolManager, defaults: UserDefaults = .standard) {
        self.tools = tools
        self.defaults = defaults
        maxConcurrent = max(1, min(4, defaults.object(forKey: "Convert.parallel") as? Int ?? 1))
    }

    var activeCount: Int { jobs.count { $0.state.isActive } }
    var hasWork: Bool { jobs.contains { !$0.state.isFinished } }

    // MARK: Staging

    /// Adds files; folders are expanded. Unsupported files inside folders are skipped.
    func stage(_ urls: [URL]) {
        var added: [StagedFile] = []
        var known = Set(staged.map(\.url))
        for url in urls.flatMap(Self.mediaFiles(in:)) where known.insert(url).inserted {
            added.append(StagedFile(url: url))
        }
        staged += added
        guard !added.isEmpty else { return }
        Task { await describe(added) }
    }

    /// Probes a few files at a time, so dropping a huge folder stays responsive.
    private func describe(_ files: [StagedFile]) async {
        guard let ffprobe = await tools.readyPaths().ffprobe else { return }
        for start in stride(from: 0, to: files.count, by: 4) {
            let batch = files[start..<min(start + 4, files.count)].map { file in
                (file, Task { await FFprobe.probe(file.url, ffprobe: ffprobe) })
            }
            for (file, probe) in batch { file.info = await probe.value }
        }
    }

    static func mediaFiles(in url: URL) -> [URL] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return [] }
        guard isFolder.boolValue else { return [url] }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants])
        return (files?.compactMap { $0 as? URL } ?? [])
            .filter { MediaKind.of($0) != .other
                && (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func unstage(_ ids: Set<UUID>) {
        staged.removeAll { ids.contains($0.id) }
    }

    /// Staged files the operation can handle.
    func matching(_ operation: ConvertOperation) -> [StagedFile] {
        staged.filter { operation.accepts(MediaKind.of($0.url)) }
    }

    /// Queues every staged file the operation can handle; others stay staged.
    func start(options: ConvertOptions) {
        guard options.operation != .inspect, options.problem == nil else { return }
        let files = matching(options.operation)
        jobs.append(contentsOf: files.map { ConvertJob(input: $0.url, options: options) })
        staged.removeAll { file in files.contains { $0.id == file.id } }
        pump()
    }

    // MARK: Commands

    func pause() {
        isPaused = true
        for job in jobs where job.state.isActive {
            stop(job)
            job.state = .queued   // restarts from the beginning; FFmpeg can't resume
            job.fraction = nil
            job.speed = nil
            job.eta = nil
        }
    }

    func resume() {
        isPaused = false
        pump()
    }

    func cancel(_ job: ConvertJob) {
        guard !job.state.isFinished else { return }
        stop(job)
        job.state = .cancelled
        onJobEnded(job)
        pump()
    }

    func cancelAll() {
        for job in jobs where !job.state.isFinished {
            stop(job)
            job.state = .cancelled
        }
    }

    func retry(_ job: ConvertJob) {
        guard job.state.isFinished else { return }
        job.state = .queued
        job.fraction = nil
        job.log = []
        job.outputPath = nil
        pump()
    }

    func remove(_ ids: Set<UUID>) {
        for job in jobs where ids.contains(job.id) { stop(job) }
        jobs.removeAll { ids.contains($0.id) }
        pump()
    }

    func clearFinished() {
        jobs.removeAll { $0.state.isFinished }
    }

    func shutdown() {
        isPaused = true
        for job in jobs where running[job.id] != nil { stop(job) }
        // The tasks won't resume before the app exits, so their cleanup can't run.
        temporaries.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    // MARK: Scheduling

    private func stop(_ job: ConvertJob) {
        running.removeValue(forKey: job.id)?.cancel()
    }

    private func pump() {
        guard !isPaused else { return }
        while running.count < maxConcurrent,
              let next = jobs.first(where: { $0.state == .queued && running[$0.id] == nil }) {
            next.state = .preparing
            running[next.id] = Task { [weak self] in await self?.run(next) }
        }
    }

    private func run(_ job: ConvertJob) async {
        let outcome: JobState
        do {
            outcome = try await perform(job)
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            outcome = fallback(job, after: error)
        }
        guard !Task.isCancelled else { return }
        running[job.id] = nil
        job.state = outcome
        job.speed = nil
        job.eta = nil
        onJobEnded(job)
        pump()
    }

    private func perform(_ job: ConvertJob) async throws -> JobState {
        let paths = await tools.readyPaths()
        try Task.checkCancellation()
        guard let ffmpeg = paths.ffmpeg, let ffprobe = paths.ffprobe else { throw ToolError.missing(.ffmpeg) }
        guard MediaKind.of(job.input) != .other else {
            throw ToolError.failed(String(localized: "Unsupported file type"))
        }
        let info = await FFprobe.probe(job.input, ffprobe: ffprobe)
        try Task.checkCancellation()

        let desired = FFmpegArguments.outputURL(input: job.input, options: job.options)
        try FileManager.default.createDirectory(at: desired.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let final = FileNames.unique(desired, reserved: reserved.union([job.input.path]))
        reserved.insert(final.path)
        let temporary = ConvertExecutor.temporaryURL(for: final)
        temporaries.insert(temporary)
        defer {
            temporaries.remove(temporary)
            reserved.remove(final.path)
            try? FileManager.default.removeItem(at: temporary)
        }

        try await ConvertExecutor.run(
            input: job.input, output: temporary, options: job.options, info: info,
            runner: FFmpegRunner(ffmpeg: ffmpeg),
            onStage: { job.state = .processing($0); job.fraction = nil },
            onProgress: { progress in
                job.fraction = progress.fraction
                job.speed = progress.speed
                job.eta = progress.eta
            },
            onLog: { job.appendLog($0) })
        try Task.checkCancellation()

        try FileManager.default.moveItem(at: temporary, to: final)
        job.outputPath = final.path
        job.fraction = 1
        return .completed
    }

    /// A folder batch ("most compatible") must not lose files: what can't be
    /// converted is copied unchanged next to the results.
    private func fallback(_ job: ConvertJob, after error: any Error) -> JobState {
        job.appendLog(error.localizedDescription)
        guard job.options.operation == .compatible else { return .failed(error.localizedDescription) }
        let folder = URL(filePath: job.options.expandedOutputDir).appending(path: "not compatible")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = FileNames.unique(folder.appending(path: job.input.lastPathComponent))
            try FileManager.default.copyItem(at: job.input, to: copy)
            job.outputPath = copy.path
            return .skipped(String(localized: "Not converted — copied unchanged to “not compatible”"))
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
