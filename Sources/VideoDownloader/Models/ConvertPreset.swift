import Foundation

/// A named, saved set of convert options. Built-ins ship with the app; custom ones
/// are user-saved and persisted. Output folder is intentionally NOT dictated by a
/// preset (it's preserved from the user's current setting when applied).
struct ConvertPreset: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var options: ConvertOptions
    var builtIn: Bool = false

    /// The curated built-in presets, one operation each.
    static func builtIns() -> [ConvertPreset] {
        var index = 0
        func make(_ name: String, _ build: (inout ConvertOptions) -> Void) -> ConvertPreset {
            var o = ConvertOptions()
            build(&o)
            // Stable identity: derived from the position in this list.
            defer { index += 1 }
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index)) ?? UUID()
            return ConvertPreset(id: id, name: String(localized: String.LocalizationValue(name)),
                                 options: o, builtIn: true)
        }
        return [
            make("Modern format · original quality (folder)") {
                $0.operation = .compatible; $0.compatibleQuality = .original
            },
            make("Modern format · visually lossless (folder)") {
                $0.operation = .compatible; $0.compatibleQuality = .visuallyLossless
            },
            make("Modern format · smaller (folder)") {
                $0.operation = .compatible; $0.compatibleQuality = .balanced
            },
            make("Image → JPEG (high quality)") {
                $0.operation = .convertImage; $0.imageFormat = .jpg; $0.imageQuality = 92
            },
            make("Image → PNG (lossless)") {
                $0.operation = .convertImage; $0.imageFormat = .png
            },
            make("Image → WebP (small)") {
                $0.operation = .convertImage; $0.imageFormat = .webp; $0.imageQuality = 80
            },
            make("MP4 · H.264 (most compatible)") {
                $0.operation = .transcode; $0.videoCodec = .h264; $0.crf = 23
                $0.audioCodec = .aac; $0.audioBitrate = 192; $0.container = .mp4
            },
            make("Compress · H.265 (smaller)") {
                $0.operation = .transcode; $0.videoCodec = .h265; $0.crf = 28
                $0.speedPreset = .medium; $0.audioCodec = .aac; $0.audioBitrate = 128; $0.container = .mp4
            },
            make("Fast MP4 · hardware (VideoToolbox)") {
                $0.operation = .transcode; $0.videoCodec = .h264; $0.useHardware = true
                $0.videoBitrate = "8M"; $0.audioCodec = .aac; $0.audioBitrate = 192; $0.container = .mp4
            },
            make("ProRes · editing (MOV)") {
                $0.operation = .transcode; $0.videoCodec = .prores; $0.audioCodec = .copy; $0.container = .mov
            },
            make("Extract audio · MP3 320") {
                $0.operation = .extractAudio; $0.audioCodec = .mp3; $0.audioBitrate = 320
            },
            make("Extract audio · M4A (AAC 256)") {
                $0.operation = .extractAudio; $0.audioCodec = .aac; $0.audioBitrate = 256
            },
            make("Extract audio · FLAC (lossless)") {
                $0.operation = .extractAudio; $0.audioCodec = .flac
            },
            make("Normalize loudness · −16 LUFS") {
                $0.operation = .normalizeAudio; $0.targetLUFS = -16
            },
            make("GIF · web (480px, 12 fps)") {
                $0.operation = .gif; $0.gifFormat = .gif; $0.gifWidth = 480; $0.gifFps = 12
            },
            make("Animated WebP (480px)") {
                $0.operation = .gif; $0.gifFormat = .webp; $0.gifWidth = 480; $0.gifFps = 15
            },
            make("Resize · 720p") {
                $0.operation = .resize; $0.resizeHeight = 720
            },
            make("Poster frame (PNG)") {
                $0.operation = .posterFrame; $0.posterTime = "00:00:01"
            },
        ]
    }
}
