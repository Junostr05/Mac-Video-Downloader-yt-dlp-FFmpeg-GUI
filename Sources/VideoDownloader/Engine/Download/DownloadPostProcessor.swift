import Foundation

enum DownloadPostProcessor {
    @MainActor
    static func run(file: URL, options: DownloadOptions, paths: ToolPaths, runner: FFmpegRunner,
                    onTemporary: (URL) -> Void,
                    onStage: (String) -> Void,
                    onProgress: @escaping @MainActor (Double) -> Void,
                    onLog: @escaping @MainActor (String) -> Void) async throws -> URL {
        let audioOnly = options.customFormat.isEmpty && options.quality.isAudioOnly
        let h264 = !audioOnly && options.wantsH264
        guard h264 || options.normalizeAudio || options.webOptimize else { return file }

        guard let ffprobe = paths.ffprobe, let info = await FFprobe.probe(file, ffprobe: ffprobe) else {
            throw ToolError.failed(String(localized: "Could not inspect the downloaded file."))
        }
        var current = file

        func replace(_ arguments: (URL) -> [String], ext: String) async throws {
            let target = current.deletingPathExtension().appendingPathExtension(ext)
            let final = target == current ? current : FileNames.unique(target)
            let temporary = ConvertExecutor.temporaryURL(for: final)
            onTemporary(temporary)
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

        let container = [Container.mov, .mkv].contains(options.container) ? options.container.rawValue : "mp4"
        let needsEncode = info.videoCodec != "h264"
        let isPicture = ["mjpeg", "png", "webp", "bmp", "tiff"].contains(info.videoCodec ?? "")
        if h264, info.hasVideo, !isPicture, needsEncode || current.pathExtension.lowercased() != container {
            onStage(String(localized: "Converting to H.264"))
            let audio = info.audioCodec == "aac" ? ["-c:a", "copy"] : ["-c:a", "aac", "-b:a", "192k"]
            var cover = ["-map", "0:disp:attached_pic?"]
            var extracted: URL?
            defer { if let extracted { try? FileManager.default.removeItem(at: extracted) } }
            if container == "mkv", let codec = info.coverCodec {
                let type = codec == "png" ? "png" : "jpeg"
                let image = FileManager.default.temporaryDirectory
                    .appending(path: "cover-\(UUID().uuidString).\(type == "png" ? "png" : "jpg")")
                extracted = image
                try await runner.run(["-i", current.path, "-map", "0:disp:attached_pic", "-c", "copy",
                                      "-f", "image2", "-update", "1", image.path],
                                     duration: nil, onProgress: { _ in }, onLog: onLog)
                cover = ["-attach", image.path, "-metadata:s:t", "mimetype=image/\(type)",
                         "-metadata:s:t", "filename=cover.\(type == "png" ? "png" : "jpg")"]
            }
            let muxer = container == "mov" && info.coverCodec != nil ? ["-f", "mp4"] : []
            try await ConvertExecutor.withSoftwareFallback(
                hardware: needsEncode && options.useHardware, discard: nil, onLog: onLog
            ) { hardware in
                try await replace({ output in
                    let video = needsEncode
                        ? FFmpegArguments.h264(hardware: hardware, crf: 19, preset: "veryfast")
                            .flatMap { $0 == "-c:v" ? ["-c:v:0"] : $0 == "-pix_fmt" ? ["-pix_fmt:v:0"] : [$0] }
                            + ["-filter:v:0", FFmpegArguments.evenSize]
                        : []
                    return ["-i", current.path, "-map", "0:V:0", "-map", "0:a?", "-map", "0:s?"] + cover
                        + ["-c:v", "copy"] + video + audio
                        + ["-c:s", container == "mkv" ? "srt" : "mov_text", "-movflags", "+faststart"]
                        + muxer + [output.path]
                }, ext: container)
            }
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
