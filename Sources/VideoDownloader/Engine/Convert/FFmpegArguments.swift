import Foundation

/// Pure recipe builder: `ConvertOptions` → FFmpeg arguments.
enum FFmpegArguments {

    /// H.264/H.265 with 4:2:0 require even dimensions.
    static let evenSize = "scale=trunc(iw/2)*2:trunc(ih/2)*2"

    // MARK: Output naming

    /// The desired output path. The queue makes it unique before writing.
    static func outputURL(input: URL, options: ConvertOptions) -> URL {
        let folder = URL(filePath: options.expandedOutputDir, directoryHint: .isDirectory)
        let stem = input.deletingPathExtension().lastPathComponent
        let (suffix, ext) = suffixAndExtension(input: input, options: options)
        return folder.appending(path: "\(stem)\(suffix).\(ext)")
    }

    private static func suffixAndExtension(input: URL, options o: ConvertOptions) -> (String, String) {
        let original = input.pathExtension.isEmpty ? "mp4" : input.pathExtension.lowercased()
        return switch o.operation {
        case .compatible:
            switch MediaKind.of(input) {
            case .image: ("", "jpg")
            case .audio: ("", "m4a")
            default:     ("", "mp4")
            }
        case .convertImage:   ("", o.imageFormat.fileExt)
        case .transcode:      ("", o.container.rawValue)
        case .trim:           ("_trim", original)
        case .resize:         ("_\(o.resizeHeight)p", original)
        case .crop:           ("_crop", original)
        case .rotate:         ("_rotated", original)
        case .speed:          ("_\(o.speedFactor.formatted(.number.precision(.fractionLength(0...2))))x", original)
        case .extractAudio:   ("", o.audioCodec.fileExt)
        case .normalizeAudio: ("_normalized", original)
        case .gain:           ("_gain", original)
        case .fade:           ("_fade", original)
        case .downmix:        ("_\(o.downmix.rawValue)", original)
        case .removeSilence:  ("_nosilence", original)
        case .gif:            ("", o.gifFormat.rawValue)
        case .posterFrame:    ("_frame", "png")
        case .contactSheet:   ("_sheet", "png")
        case .burnSubtitles:  ("_subbed", original)
        case .softSubtitles:  ("_softsub", original)
        case .custom:         ("_out", original)
        case .inspect:        ("", original)
        }
    }

    // MARK: Recipes

    /// Arguments for single-pass operations. Loudness normalisation and auto-crop
    /// need an analysis pass first and are orchestrated by `ConvertExecutor`.
    static func arguments(input: URL, output: URL, options o: ConvertOptions,
                          duration: Double?, subtitles: URL? = nil) -> [String] {
        let i = input.path, out = output.path
        let fast = faststart(output)

        switch o.operation {
        case .compatible:
            let q = o.compatibleQuality
            return switch MediaKind.of(input) {
            case .image:
                ["-i", i, "-frames:v", "1", "-q:v", "\(q.jpegQV)", out]
            case .audio:
                ["-i", i, "-vn", "-c:a", "aac", "-b:a", "\(q.audioKbps)k"] + fast + [out]
            case .video, .other:
                ["-i", i, "-map", "0:V:0?", "-map", "0:a?", "-c:v", "libx264", "-crf", "\(q.videoCRF)",
                 "-preset", "medium", "-pix_fmt", "yuv420p", "-vf", evenSize,
                 "-c:a", "aac", "-b:a", "\(q.audioKbps)k"] + fast + [out]
            }

        case .convertImage:
            var a = ["-i", i, "-frames:v", "1"]
            if o.imageMaxWidth > 0 { a += ["-vf", "scale='min(\(o.imageMaxWidth),iw)':-1"] }
            switch o.imageFormat {
            case .jpg:  a += ["-q:v", "\(jpegQuality(o.imageQuality))"]
            case .webp: a += ["-c:v", "libwebp", "-quality", "\(o.imageQuality)"]
            case .png, .tiff, .bmp: break
            }
            return a + [out]

        case .transcode:
            var a = ["-i", i] + videoCodec(o)
            if o.videoCodec != .copy && o.videoCodec != .prores {
                a += ["-vf", evenSize, "-pix_fmt", "yuv420p"]
            }
            if o.videoCodec == .h265 { a += ["-tag:v", "hvc1"] }   // QuickTime needs this tag
            return a + audioCodec(o) + fast + [out]

        case .trim:
            var a: [String] = []
            // Input seeking is fast and, when re-encoding, still frame accurate.
            if !o.trimStart.isEmpty { a += ["-ss", o.trimStart] }
            if !o.trimEnd.isEmpty { a += ["-to", o.trimEnd] }
            a += ["-i", i]
            a += o.trimLossless ? ["-map", "0", "-c", "copy", "-avoid_negative_ts", "make_zero"]
                : ["-c:v", "libx264", "-crf", "18", "-preset", "veryfast", "-vf", evenSize,
                   "-c:a", "aac", "-b:a", "192k"]
            return a + fast + [out]

        case .resize:
            return ["-i", i, "-vf", "scale=-2:\(o.resizeHeight / 2 * 2)"] + quickVideo + ["-c:a", "copy"] + fast + [out]

        case .crop:
            return ["-i", i, "-vf", "crop=\(o.cropW):\(o.cropH):\(o.cropX):\(o.cropY)"]
                + quickVideo + ["-c:a", "copy"] + fast + [out]

        case .rotate:
            return ["-i", i, "-vf", rotation(o.rotate) + "," + evenSize] + quickVideo + ["-c:a", "copy"] + fast + [out]

        case .speed:
            return ["-i", i, "-filter:v", "setpts=PTS/\(o.speedFactor),\(evenSize)",
                    "-filter:a", tempo(o.speedFactor)] + quickVideo
                + audioFor(output) + fast + [out]

        case .extractAudio:
            var a = ["-i", i, "-vn", "-c:a", o.audioCodec.encoder]
            if o.audioCodec.isLossy { a += ["-b:a", "\(o.audioBitrate)k"] }
            return a + fast + [out]

        case .gain:
            return filterAudio(input, output, "volume=\(o.gainDB)dB")

        case .fade:
            var fades: [String] = []
            if o.fadeInSec > 0 { fades.append("afade=t=in:st=0:d=\(o.fadeInSec)") }
            if o.fadeOutSec > 0, let duration, duration > o.fadeOutSec {
                fades.append("afade=t=out:st=\(duration - o.fadeOutSec):d=\(o.fadeOutSec)")
            }
            return filterAudio(input, output, fades.isEmpty ? "anull" : fades.joined(separator: ","))

        case .downmix:
            return ["-i", i, "-ac", o.downmix == .stereo ? "2" : "1", "-c:v", "copy"]
                + audioFor(output) + fast + [out]

        case .removeSilence:
            return filterAudio(input, output,
                "silenceremove=start_periods=1:start_threshold=-50dB:stop_periods=-1:stop_threshold=-50dB:stop_duration=1")

        case .gif:
            var a: [String] = []
            if !o.trimStart.isEmpty { a += ["-ss", o.trimStart] }
            if !o.trimEnd.isEmpty { a += ["-to", o.trimEnd] }
            a += ["-i", i]
            let scale = "fps=\(o.gifFps),scale=\(o.gifWidth):-1:flags=lanczos"
            if o.gifFormat == .gif {
                return a + ["-filter_complex", "\(scale),split[a][b];[a]palettegen[p];[b][p]paletteuse",
                            "-loop", "0", out]
            }
            return a + ["-vf", scale, "-loop", "0", "-an", "-c:v", "libwebp", out]

        case .posterFrame:
            return ["-ss", o.posterTime, "-i", i, "-frames:v", "1", "-update", "1", out]

        case .contactSheet:
            let count = max(1, o.sheetColumns * o.sheetRows)
            let interval = max(0.04, (duration ?? Double(count)) / Double(count))
            return ["-i", i, "-vf", "fps=1/\(interval),scale=320:-1,tile=\(o.sheetColumns)x\(o.sheetRows)",
                    "-frames:v", "1", "-update", "1", out]

        case .burnSubtitles:
            // `subtitles` is a symlink with a harmless name, so no filter escaping is needed.
            return ["-i", i, "-vf", "subtitles=\((subtitles ?? input).path),\(evenSize)",
                    "-c:v", "libx264", "-crf", "20", "-preset", "veryfast", "-c:a", "copy"] + fast + [out]

        case .softSubtitles:
            let codec = output.pathExtension.lowercased() == "mkv" ? "srt" : "mov_text"
            return ["-i", i, "-i", o.subtitleFile, "-map", "0", "-map", "1", "-c", "copy", "-c:s", codec, out]

        case .custom:
            return ["-i", i] + CommandLineText.split(o.customArgs) + [out]

        case .normalizeAudio, .inspect:
            return []
        }
    }

    static func loudnormMeasure(input: URL, target: Double) -> [String] {
        ["-i", input.path, "-vn", "-af", "loudnorm=I=\(target):TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"]
    }

    static func loudnormApply(input: URL, output: URL, target: Double, measured m: LoudnormMeasurement) -> [String] {
        let filter = "loudnorm=I=\(target):TP=-1.5:LRA=11:measured_I=\(m.inputI):measured_TP=\(m.inputTP)"
            + ":measured_LRA=\(m.inputLRA):measured_thresh=\(m.inputThresh):offset=\(m.targetOffset):linear=true"
        // loudnorm upsamples internally to 192 kHz; bring it back to 48 kHz.
        return ["-i", input.path, "-af", filter, "-ar", "48000", "-c:v", "copy"]
            + audioFor(output) + faststart(output) + [output.path]
    }

    static func cropDetect(input: URL) -> [String] {
        ["-i", input.path, "-vf", "cropdetect=round=2", "-frames:v", "300", "-f", "null", "-"]
    }

    static func cropApply(input: URL, output: URL, crop: String) -> [String] {
        ["-i", input.path, "-vf", crop] + quickVideo + ["-c:a", "copy"] + faststart(output) + [output.path]
    }

    /// Last `crop=W:H:X:Y` printed by cropdetect.
    static func detectedCrop(in log: String) -> String? {
        log.matches(of: /crop=\d+:\d+:\d+:\d+/).last.map { String($0.0) }
    }

    /// Human-readable preview for "copy command".
    static func command(input: URL, options: ConvertOptions) -> String {
        let output = outputURL(input: input, options: options)
        switch options.operation {
        case .inspect:
            return "ffprobe " + CommandLineText.join(FFprobe.arguments(input))
        case .normalizeAudio:
            return "ffmpeg " + CommandLineText.join(loudnormMeasure(input: input, target: options.targetLUFS))
        case .crop where options.cropMode == .auto:
            return "ffmpeg " + CommandLineText.join(cropDetect(input: input))
        default:
            return "ffmpeg " + CommandLineText.join(arguments(input: input, output: output, options: options, duration: nil))
        }
    }

    // MARK: Building blocks

    private static let quickVideo = ["-c:v", "libx264", "-crf", "20", "-preset", "veryfast"]

    /// An audio encoder that the output container actually accepts.
    static func audioFor(_ output: URL) -> [String] {
        switch output.pathExtension.lowercased() {
        case "mp3": ["-c:a", "libmp3lame", "-b:a", "192k"]
        case "flac": ["-c:a", "flac"]
        case "wav": ["-c:a", "pcm_s16le"]
        case "aif", "aiff": ["-c:a", "pcm_s16be"]
        case "opus", "ogg", "oga", "webm": ["-c:a", "libopus", "-b:a", "160k"]
        default: ["-c:a", "aac", "-b:a", "192k"]
        }
    }

    private static func filterAudio(_ input: URL, _ output: URL, _ filter: String) -> [String] {
        ["-i", input.path, "-af", filter, "-c:v", "copy"] + audioFor(output) + faststart(output) + [output.path]
    }

    private static func videoCodec(_ o: ConvertOptions) -> [String] {
        guard o.videoCodec != .copy else { return ["-c:v", "copy"] }
        if o.videoCodec == .prores {
            return ["-c:v", o.videoCodec.encoder(hardware: o.useHardware), "-profile:v", "3"]
        }
        let hardware = o.useHardware && o.videoCodec.supportsHardware
        var a = ["-c:v", o.videoCodec.encoder(hardware: hardware)]
        if hardware || o.useBitrate || !o.videoCodec.usesCRF {
            a += ["-b:v", o.videoBitrate]
        } else {
            a += ["-crf", "\(o.crf)"]
            if o.videoCodec == .h264 || o.videoCodec == .h265 { a += ["-preset", o.speedPreset.rawValue] }
            if o.videoCodec == .vp9 { a += ["-b:v", "0"] }
        }
        return a
    }

    private static func audioCodec(_ o: ConvertOptions) -> [String] {
        guard o.audioCodec != .copy else { return ["-c:a", "copy"] }
        var a = ["-c:a", o.audioCodec.encoder]
        if o.audioCodec.isLossy { a += ["-b:a", "\(o.audioBitrate)k"] }
        return a
    }

    private static func faststart(_ output: URL) -> [String] {
        ["mp4", "mov", "m4a"].contains(output.pathExtension.lowercased()) ? ["-movflags", "+faststart"] : []
    }

    private static func rotation(_ mode: RotateMode) -> String {
        switch mode {
        case .cw90: "transpose=1"
        case .ccw90: "transpose=2"
        case .r180: "transpose=1,transpose=1"
        case .flipH: "hflip"
        case .flipV: "vflip"
        }
    }

    private static func jpegQuality(_ quality: Int) -> Int {
        let clamped = min(100, max(1, quality))
        return Int((31 - Double(clamped - 1) / 99 * 29).rounded())
    }

    /// `atempo` accepts 0.5–2.0 per stage, so chain stages for other factors.
    static func tempo(_ factor: Double) -> String {
        var rest = factor
        var stages: [String] = []
        while rest > 2 { stages.append("atempo=2.0"); rest /= 2 }
        while rest < 0.5 { stages.append("atempo=0.5"); rest /= 0.5 }
        stages.append("atempo=\(rest)")
        return stages.joined(separator: ",")
    }
}
