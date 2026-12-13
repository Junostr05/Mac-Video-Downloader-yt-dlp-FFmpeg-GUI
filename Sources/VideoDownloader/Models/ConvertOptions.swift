import Foundation

/// What kind of media a file is, by extension. Drives the smart `.compatible`
/// operation and folder filtering.
enum MediaKind: Sendable {
    case image, video, audio, other

    static let imageExts: Set<String> = ["jpg","jpeg","png","webp","tiff","tif","bmp","gif","qoi","ppm","apng","heic","heif"]
    static let videoExts: Set<String> = ["mp4","mov","mkv","webm","avi","m4v","flv","wmv","mpg","mpeg","ts","3gp","ogv","mts"]
    static let audioExts: Set<String> = ["mp3","m4a","aac","flac","wav","opus","ogg","oga","aiff","aif","wma","alac"]

    static func of(_ url: URL) -> MediaKind {
        let e = url.pathExtension.lowercased()
        if imageExts.contains(e) { return .image }
        if videoExts.contains(e) { return .video }
        if audioExts.contains(e) { return .audio }
        return .other
    }
}

/// Quality tier for the smart `.compatible` operation.
enum CompatibleQuality: String, CaseIterable, Codable, Identifiable, Sendable {
    case original, visuallyLossless, balanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .original:         return String(localized: "Original quality")
        case .visuallyLossless: return String(localized: "Visually lossless")
        case .balanced:         return String(localized: "Balanced")
        }
    }
    /// H.264 CRF for video (lower = better).
    var videoCRF: Int {
        switch self { case .original: return 16; case .visuallyLossless: return 18; case .balanced: return 22 }
    }
    /// mjpeg `-q:v` for photos (2 = best).
    var jpegQV: Int {
        switch self { case .original: return 2; case .visuallyLossless: return 3; case .balanced: return 5 }
    }
    /// AAC audio bitrate (kbps).
    var audioKbps: Int {
        switch self { case .original: return 320; case .visuallyLossless: return 256; case .balanced: return 192 }
    }
}

enum ImageFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case jpg, png, webp, tiff, bmp
    var id: String { rawValue }
    var label: String {
        switch self {
        case .jpg:  return String(localized: "JPEG (compatible)")
        case .png:  return String(localized: "PNG (lossless)")
        case .webp: return String(localized: "WebP (small)")
        case .tiff: return String(localized: "TIFF (lossless)")
        case .bmp:  return "BMP"
        }
    }
    var fileExt: String { self == .jpg ? "jpg" : rawValue }
    /// Formats with a quality knob (lossy).
    var usesQuality: Bool { self == .jpg || self == .webp }
}

enum ConvertOperation: String, CaseIterable, Codable, Identifiable, Sendable {
    case compatible, transcode, convertImage
    case trim, resize, crop, rotate, speed
    case extractAudio, normalizeAudio, gain, fade, downmix, removeSilence
    case gif, posterFrame, contactSheet
    case burnSubtitles, softSubtitles
    case inspect, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compatible:     return String(localized: "Make compatible")
        case .transcode:      return String(localized: "Convert video")
        case .convertImage:   return String(localized: "Convert photo")
        case .trim:           return String(localized: "Trim / cut")
        case .resize:         return String(localized: "Resize")
        case .crop:           return String(localized: "Crop")
        case .rotate:         return String(localized: "Rotate / flip")
        case .speed:          return String(localized: "Change speed")
        case .extractAudio:   return String(localized: "Extract audio")
        case .normalizeAudio: return String(localized: "Normalize loudness")
        case .gain:           return String(localized: "Volume gain")
        case .fade:           return String(localized: "Fade in / out")
        case .downmix:        return String(localized: "Downmix channels")
        case .removeSilence:  return String(localized: "Remove silence")
        case .gif:            return String(localized: "GIF / animated WebP")
        case .posterFrame:    return String(localized: "Poster frame")
        case .contactSheet:   return String(localized: "Contact sheet")
        case .burnSubtitles:  return String(localized: "Burn-in subtitles")
        case .softSubtitles:  return String(localized: "Add soft subtitles")
        case .inspect:        return String(localized: "Inspect (ffprobe)")
        case .custom:         return String(localized: "Custom command")
        }
    }

    /// Operations whose output is audio-only (drives default container/extension).
    var isAudioOutput: Bool {
        switch self {
        case .extractAudio: return true
        default: return false
        }
    }

    var producesImage: Bool { self == .posterFrame || self == .contactSheet || self == .convertImage }

    /// Whether FFmpeg can do this with a file of that kind.
    func accepts(_ kind: MediaKind) -> Bool {
        switch self {
        case .inspect, .custom:
            true
        case .compatible:
            kind != .other
        case .convertImage:
            kind == .image
        case .trim, .speed, .extractAudio, .normalizeAudio, .gain, .fade, .downmix, .removeSilence:
            kind == .video || kind == .audio
        case .transcode, .resize, .crop, .rotate, .gif, .posterFrame, .contactSheet, .burnSubtitles, .softSubtitles:
            kind == .video
        }
    }

    var symbol: String {
        switch self {
        case .compatible:     "checkmark.seal"
        case .transcode:      "arrow.down.right.and.arrow.up.left"
        case .convertImage:   "photo"
        case .trim:           "scissors"
        case .resize:         "arrow.up.left.and.arrow.down.right"
        case .crop:           "crop"
        case .rotate:         "rotate.right"
        case .speed:          "gauge.with.needle"
        case .extractAudio:   "waveform"
        case .normalizeAudio: "speaker.wave.2"
        case .gain:           "speaker.plus"
        case .fade:           "waveform.path.ecg"
        case .downmix:        "hifispeaker.2"
        case .removeSilence:  "speaker.slash"
        case .gif:            "photo.stack"
        case .posterFrame:    "photo.on.rectangle"
        case .contactSheet:   "square.grid.3x3"
        case .burnSubtitles:  "captions.bubble.fill"
        case .softSubtitles:  "captions.bubble"
        case .inspect:        "info.circle"
        case .custom:         "terminal"
        }
    }
}

enum OperationGroup: CaseIterable, Identifiable {
    case convert, video, audio, images, subtitles, advanced
    var id: Self { self }

    var label: String {
        switch self {
        case .convert:   String(localized: "Convert")
        case .video:     String(localized: "Edit video")
        case .audio:     String(localized: "Audio")
        case .images:    String(localized: "Stills and animation")
        case .subtitles: String(localized: "Subtitles")
        case .advanced:  String(localized: "Advanced")
        }
    }

    var operations: [ConvertOperation] {
        switch self {
        case .convert:   [.compatible, .transcode, .convertImage]
        case .video:     [.trim, .resize, .crop, .rotate, .speed]
        case .audio:     [.extractAudio, .normalizeAudio, .gain, .fade, .downmix, .removeSilence]
        case .images:    [.gif, .posterFrame, .contactSheet]
        case .subtitles: [.burnSubtitles, .softSubtitles]
        case .advanced:  [.inspect, .custom]
        }
    }
}

enum ConvVideoCodec: String, CaseIterable, Codable, Identifiable, Sendable {
    case h264, h265, av1, vp9, prores, copy
    var id: String { rawValue }
    var label: String {
        switch self {
        case .h264: return "H.264"
        case .h265: return "H.265 (HEVC)"
        case .av1:  return "AV1"
        case .vp9:  return "VP9"
        case .prores: return "ProRes"
        case .copy: return String(localized: "Copy (no re-encode)")
        }
    }
    var supportsHardware: Bool { self == .h264 || self == .h265 || self == .prores }
    var usesCRF: Bool { self == .h264 || self == .h265 || self == .av1 || self == .vp9 }

    func encoder(hardware: Bool) -> String {
        switch self {
        case .h264:   return hardware ? "h264_videotoolbox" : "libx264"
        case .h265:   return hardware ? "hevc_videotoolbox" : "libx265"
        case .av1:    return "libsvtav1"
        case .vp9:    return "libvpx-vp9"
        case .prores: return hardware ? "prores_videotoolbox" : "prores_ks"
        case .copy:   return "copy"
        }
    }
}

enum ConvAudioCodec: String, CaseIterable, Codable, Identifiable, Sendable {
    case aac, mp3, opus, flac, alac, ac3, wav, copy
    var id: String { rawValue }
    var label: String { self == .copy ? String(localized: "Copy") : rawValue.uppercased() }
    var encoder: String {
        switch self {
        case .aac:  return "aac"
        case .mp3:  return "libmp3lame"
        case .opus: return "libopus"
        case .flac: return "flac"
        case .alac: return "alac"
        case .ac3:  return "ac3"
        case .wav:  return "pcm_s16le"
        case .copy: return "copy"
        }
    }
    /// File extension when this is the sole (audio-only) output.
    var fileExt: String {
        switch self {
        case .aac, .alac: return "m4a"
        case .mp3:  return "mp3"
        case .opus: return "opus"
        case .flac: return "flac"
        case .ac3:  return "ac3"
        case .wav:  return "wav"
        case .copy: return "m4a"
        }
    }
    var isLossy: Bool { self == .aac || self == .mp3 || self == .opus || self == .ac3 }
}

enum EncoderSpeed: String, CaseIterable, Codable, Identifiable, Sendable {
    case ultrafast, superfast, veryfast, faster, fast, medium, slow, slower, veryslow
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum ConvContainer: String, CaseIterable, Codable, Identifiable, Sendable {
    case mp4, mov, mkv, webm
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

enum RotateMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case cw90, ccw90, r180, flipH, flipV
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cw90:  return String(localized: "90° clockwise")
        case .ccw90: return String(localized: "90° counter-clockwise")
        case .r180:  return "180°"
        case .flipH: return String(localized: "Flip horizontal")
        case .flipV: return String(localized: "Flip vertical")
        }
    }
}

enum DownmixMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case stereo, mono
    var id: String { rawValue }
    var label: String { self == .stereo ? String(localized: "Stereo") : String(localized: "Mono") }
}

enum CropMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case auto, manual
    var id: String { rawValue }
    var label: String { self == .auto ? String(localized: "Auto-detect black bars") : String(localized: "Manual rectangle") }
}

enum GifFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case gif, webp
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

/// Flat parameter bag for all convert operations (mirrors `DownloadOptions`).
struct ConvertOptions: Codable, Equatable, Sendable {
    var operation: ConvertOperation = .transcode

    // Transcode / compress
    var videoCodec: ConvVideoCodec = .h264
    var useHardware: Bool = false                 // VideoToolbox
    var crf: Int = 23
    var useBitrate: Bool = false
    var videoBitrate: String = "5M"
    var speedPreset: EncoderSpeed = .medium
    var audioCodec: ConvAudioCodec = .aac
    var audioBitrate: Int = 192                   // kbps
    var container: ConvContainer = .mp4

    // Trim
    var trimStart: String = ""                    // HH:MM:SS(.ms) or seconds
    var trimEnd: String = ""
    var trimLossless: Bool = true

    // Resize
    var resizeHeight: Int = 720                   // width auto (-2), aspect kept

    // Crop
    var cropMode: CropMode = .auto
    var cropW: Int = 1280
    var cropH: Int = 720
    var cropX: Int = 0
    var cropY: Int = 0

    // Rotate
    var rotate: RotateMode = .cw90

    // Speed
    var speedFactor: Double = 2.0                 // 2 = 2× faster, 0.5 = half speed

    // Audio
    var targetLUFS: Double = -16
    var gainDB: Double = 0
    var fadeInSec: Double = 0
    var fadeOutSec: Double = 0
    var downmix: DownmixMode = .stereo

    // GIF / WebP
    var gifFormat: GifFormat = .gif
    var gifFps: Int = 12
    var gifWidth: Int = 480

    // Poster / contact sheet
    var posterTime: String = "00:00:01"
    var sheetColumns: Int = 4
    var sheetRows: Int = 4

    // Smart "most compatible" operation
    var compatibleQuality: CompatibleQuality = .visuallyLossless

    // Image conversion
    var imageFormat: ImageFormat = .jpg
    var imageQuality: Int = 90        // 1–100, higher = better (JPEG/WebP)
    var imageMaxWidth: Int = 0        // 0 = keep original size

    // Subtitles
    var subtitleFile: String = ""

    // Custom
    var customArgs: String = ""

    // Output
    var outputDir: String = NSString(string: "~/Downloads").expandingTildeInPath

    static let `default` = ConvertOptions()

    var expandedOutputDir: String { (outputDir as NSString).expandingTildeInPath }

    /// Why the operation can't start yet, or nil when the settings are complete.
    var problem: String? {
        func badTime(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespaces).isEmpty && Format.seconds(from: text) == nil
        }
        switch operation {
        case .trim, .gif:
            if badTime(trimStart) || badTime(trimEnd) {
                return String(localized: "Enter times as seconds or HH:MM:SS.")
            }
            if operation == .trim && trimStart.isEmpty && trimEnd.isEmpty {
                return String(localized: "Enter a start or end time.")
            }
            if let start = Format.seconds(from: trimStart), let end = Format.seconds(from: trimEnd), end <= start {
                return String(localized: "The end must be after the start.")
            }
        case .posterFrame:
            if Format.seconds(from: posterTime) == nil { return String(localized: "Enter times as seconds or HH:MM:SS.") }
        case .softSubtitles:
            if subtitleFile.isEmpty { return String(localized: "Choose a subtitle file.") }
        case .fade:
            if fadeInSec == 0 && fadeOutSec == 0 { return String(localized: "Set a fade-in or fade-out duration.") }
        case .gain:
            if gainDB == 0 { return String(localized: "Set a volume change.") }
        case .custom:
            if customArgs.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: "Enter FFmpeg arguments.") }
        default:
            break
        }
        return nil
    }

    /// Short human summary of the settings, for preset rows.
    var summary: String {
        switch operation {
        case .compatible:
            return "JPEG · MP4 · M4A, \(compatibleQuality.label)"
        case .transcode:
            var p = [videoCodec.label]
            if videoCodec.usesCRF && !useHardware && !useBitrate { p.append("CRF \(crf)") }
            else if videoCodec != .copy { p.append(videoBitrate) }
            p.append(container.label)
            if useHardware { p.append("HW") }
            return p.joined(separator: " · ")
        case .extractAudio:
            return audioCodec.label + (audioCodec.isLossy ? " \(audioBitrate) kbps" : "")
        case .convertImage:
            var p = [imageFormat.label]
            if imageFormat.usesQuality { p.append("q\(imageQuality)") }
            if imageMaxWidth > 0 { p.append("≤\(imageMaxWidth)px") }
            return p.joined(separator: " · ")
        case .resize:          return "\(resizeHeight)p"
        case .normalizeAudio:  return "\(Int(targetLUFS)) LUFS"
        case .gif:             return "\(gifFormat.label) · \(gifWidth)px · \(gifFps) fps"
        case .speed:           return "\(speedFactor)×"
        case .downmix:         return downmix.label
        default:               return operation.label
        }
    }
}
