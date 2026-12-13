import Foundation

struct FFmpegProgress: Sendable, Equatable {
    var seconds: Double?
    var speed: Double?
    var fraction: Double?
    var eta: Double?
}

/// Parses `-progress pipe:1` output (`key=value` blocks ending in `progress=…`).
struct FFmpegProgressParser {
    private var pending = FFmpegProgress()
    let duration: Double?

    init(duration: Double?) { self.duration = duration }

    mutating func feed(_ line: String) -> FFmpegProgress? {
        guard let equals = line.firstIndex(of: "=") else { return nil }
        let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        switch line[..<equals] {
        case "out_time_us":
            if let v = Double(value), v >= 0 { pending.seconds = v / 1_000_000 }
        case "speed":
            pending.speed = Double(value.replacingOccurrences(of: "x", with: ""))
        case "progress":
            var result = pending
            pending = FFmpegProgress()
            if let seconds = result.seconds, let duration, duration > 0 {
                result.fraction = min(1, seconds / duration)
                if let speed = result.speed, speed > 0 {
                    result.eta = max(0, duration - seconds) / speed
                }
            }
            return result
        default:
            break
        }
        return nil
    }
}

struct LoudnormMeasurement: Equatable, Sendable {
    var inputI, inputTP, inputLRA, inputThresh, targetOffset: String

    /// loudnorm prints its JSON object at the end of stderr.
    static func parse(_ log: String) -> LoudnormMeasurement? {
        guard let start = log.range(of: "{", options: .backwards),
              let end = log.range(of: "}", options: .backwards),
              start.lowerBound < end.lowerBound,
              let object = try? JSONSerialization.jsonObject(
                  with: Data(log[start.lowerBound..<end.upperBound].utf8)) as? [String: String],
              let i = object["input_i"], let tp = object["input_tp"], let lra = object["input_lra"],
              let thresh = object["input_thresh"], let offset = object["target_offset"],
              Double(i)?.isFinite == true else { return nil }
        return LoudnormMeasurement(inputI: i, inputTP: tp, inputLRA: lra, inputThresh: thresh, targetOffset: offset)
    }
}

/// Runs one FFmpeg invocation with live progress. Cancelling the task stops FFmpeg.
struct FFmpegRunner: Sendable {
    var ffmpeg: URL

    @MainActor
    @discardableResult
    func run(_ arguments: [String], duration: Double?,
             onProgress: (FFmpegProgress) -> Void,
             onLog: (String) -> Void) async throws -> String {
        let child = ChildProcess(executable: ffmpeg, arguments:
            ["-hide_banner", "-nostats", "-nostdin", "-y", "-progress", "pipe:1"] + arguments)
        var parser = FFmpegProgressParser(duration: duration)
        var tail: [String] = []
        let status = try await withTaskCancellationHandler {
            try child.start()
            for await line in child.output {
                if line.source == .stdout, let progress = parser.feed(line.text) {
                    onProgress(progress)
                } else if line.source == .stderr {
                    tail.append(line.text)
                    if tail.count > 200 { tail.removeFirst(50) }
                    onLog(line.text)
                }
            }
            return await child.wait()
        } onCancel: {
            child.terminate()
        }
        try Task.checkCancellation()
        guard status == 0 else {
            let reason = tail.last { !$0.isEmpty && !$0.hasPrefix("Conversion failed") }
            throw ToolError.failed(reason ?? String(localized: "FFmpeg stopped with error \(status)."))
        }
        return tail.joined(separator: "\n")
    }

    @MainActor
    func measureLoudness(_ input: URL, target: Double, duration: Double?,
                         onLog: (String) -> Void) async throws -> LoudnormMeasurement {
        let log = try await run(FFmpegArguments.loudnormMeasure(input: input, target: target),
                                duration: duration, onProgress: { _ in }, onLog: onLog)
        guard let measured = LoudnormMeasurement.parse(log) else {
            throw ToolError.failed(String(localized: "Could not measure the loudness (is the audio silent?)."))
        }
        return measured
    }
}
