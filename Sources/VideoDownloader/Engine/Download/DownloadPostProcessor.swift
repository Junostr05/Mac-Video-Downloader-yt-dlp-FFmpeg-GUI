import Foundation

/// Steps the app does with FFmpeg after yt-dlp: they cannot be expressed reliably
/// as yt-dlp post-processor arguments.
enum DownloadPostProcessor {
    @MainActor
    static func run(file: URL, options: DownloadOptions, paths: ToolPaths, runner: FFmpegRunner,
                    onStage: (String) -> Void,
                    onProgress: @escaping @MainActor (Double) -> Void,
                    onLog: @escaping @MainActor (String) -> Void) async throws -> URL {
        let audioOnly = options.customFormat.isEmpty && options.quality.isAudioOnly
        let forceH264 = !audioOnly && options.codecPreset == .forceH264
        guard forceH264 || options.normalizeAudio || options.webOptimize else { return file }

        guard let ffprobe = paths.ffprobe, let info = await FFprobe.probe(file, ffprobe: ffprobe) else {
            throw ToolError.failed(String(localized: "Could not inspect the downloaded file."))
        }
        var current = file

        func replace(_ arguments: (URL) -> [String], ext: String) async throws {
            let target = current.deletingPathExtension().appendingPathExtension(ext)
            let final = target == current ? current : FileNames.unique(target)
            let temporary = ConvertExecutor.temporaryURL(for: final)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try await runner.run(arguments(temporary), duration: info.duration,
                                 onProgress: { onProgress($0.fraction ?? 0) }, onLog: onLog)
            if final == current {
                _ = try FileManager.default.replaceItemAt(final, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: final)
                try FileManager.default.removeItem(at: current)
                current = final
            }
        }

        if forceH264, info.hasVideo, info.videoCodec != "h264" {
            onStage(String(localized: "Converting to H.264"))
            try await replace({ output in
                ["-i", current.path, "-map", "0:v:0", "-map", "0:a?", "-c:v", "libx264", "-crf", "19",
                 "-preset", "veryfast", "-pix_fmt", "yuv420p", "-vf", FFmpegArguments.evenSize,
                 "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", output.path]
            }, ext: "mp4")
        }

        if options.normalizeAudio, info.hasAudio {
            onStage(String(localized: "Analyzing loudness"))
            let measured = try await runner.measureLoudness(
                current, target: -16, duration: info.duration, onLog: onLog)
            onStage(String(localized: "Normalizing loudness"))
            try await replace({ output in
                FFmpegArguments.loudnormApply(input: current, output: output, target: -16, measured: measured)
            }, ext: current.pathExtension)
        }

        if options.webOptimize, ["mp4", "mov", "m4a"].contains(current.pathExtension.lowercased()) {
            onStage(String(localized: "Optimizing for streaming"))
            try await replace({ output in
                ["-i", current.path, "-map", "0", "-c", "copy", "-movflags", "+faststart", output.path]
            }, ext: current.pathExtension)
        }
        return current
    }
}
