import Foundation

enum ConvertExecutor {

    static func temporaryURL(for final: URL) -> URL {
        let stem = final.deletingPathExtension().lastPathComponent
        return final.deletingLastPathComponent()
            .appending(path: ".\(stem).\(UUID().uuidString.prefix(8)).part.\(final.pathExtension)")
    }

    static func targetDuration(options o: ConvertOptions, info: MediaFileInfo?) -> Double? {
        guard let duration = info?.duration else { return nil }
        switch o.operation {
        case .speed: return duration / max(0.01, o.speedFactor)
        case .trim, .gif:
            let start = Format.seconds(from: o.trimStart) ?? 0
            let end = Format.seconds(from: o.trimEnd) ?? duration
            return max(0.1, min(end, duration) - start)
        default: return duration
        }
    }

    @MainActor
    static func withSoftwareFallback(hardware: Bool, discard: URL?, onLog: (String) -> Void,
                                     _ encode: (Bool) async throws -> Void) async throws {
        do {
            try await encode(hardware)
        } catch ToolError.failed(let reason) where hardware {
            onLog(reason)
            onLog("Hardware encoder failed, using the processor instead.")
            if let discard { try? FileManager.default.removeItem(at: discard) }
            try await encode(false)
        }
    }

    @MainActor
    static func run(input: URL, output: URL, options: ConvertOptions, info: MediaFileInfo?,
                    runner: FFmpegRunner,
                    onStage: (String) -> Void,
                    onProgress: (FFmpegProgress) -> Void,
                    onLog: (String) -> Void) async throws {
        try await withSoftwareFallback(hardware: options.useHardware, discard: output, onLog: onLog) { hardware in
            var attempt = options
            attempt.useHardware = hardware
            try await perform(input: input, output: output, options: attempt, info: info, runner: runner,
                              onStage: onStage, onProgress: onProgress, onLog: onLog)
        }
    }

    @MainActor
    private static func perform(input: URL, output: URL, options: ConvertOptions, info: MediaFileInfo?,
                    runner: FFmpegRunner,
                    onStage: (String) -> Void,
                    onProgress: (FFmpegProgress) -> Void,
                    onLog: (String) -> Void) async throws {
        let label = options.operation.label
        let duration = targetDuration(options: options, info: info)

        if ["heic", "heif"].contains(input.pathExtension.lowercased()),
           options.operation == .compatible || options.operation == .convertImage {
            onStage(label)
            try await convertHEIC(input: input, output: output, options: options, runner: runner, onLog: onLog)
            return
        }

        switch options.operation {
        case .normalizeAudio:
            onStage(String(localized: "Analyzing loudness"))
            let measured = try await runner.measureLoudness(input, target: options.targetLUFS,
                                                            duration: info?.duration, onLog: onLog)
            onStage(String(localized: "Normalizing loudness"))
            try await runner.run(FFmpegArguments.loudnormApply(input: input, output: output,
                                                               target: options.targetLUFS, measured: measured),
                                 duration: duration, onProgress: onProgress, onLog: onLog)

        case .crop where options.cropMode == .auto:
            onStage(String(localized: "Detecting black bars"))
            let log = try await runner.run(FFmpegArguments.cropDetect(input: input),
                                           duration: nil, onProgress: { _ in }, onLog: onLog)
            guard let crop = FFmpegArguments.detectedCrop(in: log) else {
                throw ToolError.failed(String(localized: "Could not detect black bars."))
            }
            onStage(label)
            try await runner.run(FFmpegArguments.cropApply(input: input, output: output, crop: crop,
                                                           options: options),
                                 duration: duration, onProgress: onProgress, onLog: onLog)

        default:
            var link: URL?
            defer { if let link { try? FileManager.default.removeItem(at: link) } }
            if options.operation == .burnSubtitles {
                let source = options.subtitleFile.isEmpty ? input : URL(filePath: options.subtitleFile)
                let alias = FileManager.default.temporaryDirectory
                    .appending(path: "subs-\(UUID().uuidString).\(source.pathExtension)")
                try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
                link = alias
            }
            onStage(label)
            try await runner.run(FFmpegArguments.arguments(input: input, output: output, options: options,
                                                           duration: info?.duration, subtitles: link),
                                 duration: duration, onProgress: onProgress, onLog: onLog)
        }
    }

    @MainActor
    private static func convertHEIC(input: URL, output: URL, options: ConvertOptions,
                                    runner: FFmpegRunner, onLog: (String) -> Void) async throws {
        let format = options.operation == .compatible ? ImageFormat.jpg : options.imageFormat
        let resize = options.operation == .convertImage && options.imageMaxWidth > 0
        let direct = format != .webp && !resize
        let target = direct ? output : FileManager.default.temporaryDirectory
            .appending(path: "heic-\(UUID().uuidString).png")
        defer { if !direct { try? FileManager.default.removeItem(at: target) } }

        let sipsFormat = switch direct ? format : .png {
        case .jpg: "jpeg"
        case .tiff: "tiff"
        case .bmp: "bmp"
        default: "png"
        }
        let result = try await ProcessRunner.capture(
            URL(filePath: "/usr/bin/sips"), ["-s", "format", sipsFormat, input.path, "--out", target.path])
        guard result.status == 0, FileManager.default.fileExists(atPath: target.path) else {
            throw ToolError.failed(String(localized: "Could not read this HEIC image."))
        }
        guard !direct else { return }
        var second = options
        second.operation = .convertImage
        second.imageFormat = format
        try await runner.run(FFmpegArguments.arguments(input: target, output: output, options: second, duration: nil),
                             duration: nil, onProgress: { _ in }, onLog: onLog)
    }
}
