import Foundation

struct MediaFileInfo: Sendable, Equatable {
    struct Stream: Sendable, Equatable, Identifiable {
        var id: Int
        var type: String
        var codec: String
        var detail: String
    }

    var duration: Double?
    var width: Int?
    var height: Int?
    var videoCodec: String?
    var audioCodec: String?
    var coverCodec: String?
    var bitrate: Int64?
    var size: Int64?
    var container: String?
    var streams: [Stream] = []

    var hasVideo: Bool { videoCodec != nil }
    var hasAudio: Bool { audioCodec != nil }

    var summary: String {
        var parts: [String] = []
        if let width, let height { parts.append("\(width)×\(height)") }
        if let videoCodec { parts.append(videoCodec) }
        if let audioCodec { parts.append(audioCodec) }
        if let duration, duration > 0.5 { parts.append(Format.duration(duration)) }
        if let size { parts.append(Format.bytes(size)) }
        return parts.joined(separator: " · ")
    }
}

enum FFprobe {
    static func probe(_ url: URL, ffprobe: URL) async -> MediaFileInfo? {
        guard let result = try? await ProcessRunner.capture(ffprobe, arguments(url)), result.status == 0 else {
            return nil
        }
        return parse(Data(result.stdout.utf8))
    }

    static func arguments(_ url: URL) -> [String] {
        ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", url.path]
    }

    static func parse(_ data: Data) -> MediaFileInfo? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streams = json["streams"] as? [[String: Any]] else { return nil }
        var info = MediaFileInfo()
        if let format = json["format"] as? [String: Any] {
            info.duration = (format["duration"] as? String).flatMap(Double.init)
            info.bitrate = (format["bit_rate"] as? String).flatMap(Int64.init)
            info.size = (format["size"] as? String).flatMap(Int64.init)
            info.container = format["format_long_name"] as? String
        }
        for (index, stream) in streams.enumerated() {
            let type = stream["codec_type"] as? String ?? "data"
            let codec = stream["codec_name"] as? String ?? "?"
            let isCover = (stream["disposition"] as? [String: Any])?["attached_pic"] as? Int == 1
            var detail: [String] = []
            if type == "video", let w = stream["width"] as? Int, let h = stream["height"] as? Int {
                detail.append("\(w)×\(h)")
                if let rate = frameRate(stream["avg_frame_rate"] as? String), !isCover {
                    detail.append(String(format: "%.3g fps", rate))
                }
            }
            if type == "audio" {
                if let rate = stream["sample_rate"] as? String, let hz = Double(rate) {
                    detail.append(String(format: "%.3g kHz", hz / 1000))
                }
                if let channels = stream["channels"] as? Int {
                    detail.append(String(localized: "\(channels) channels"))
                }
            }
            if let language = (stream["tags"] as? [String: Any])?["language"] as? String, language != "und" {
                detail.append(language)
            }
            info.streams.append(.init(id: index, type: type, codec: codec, detail: detail.joined(separator: " · ")))

            if type == "video", !isCover, info.videoCodec == nil {
                info.videoCodec = codec
                info.width = stream["width"] as? Int
                info.height = stream["height"] as? Int
            } else if type == "video", isCover {
                info.coverCodec = codec
            } else if type == "audio", info.audioCodec == nil {
                info.audioCodec = codec
            }
        }
        return info
    }

    private static func frameRate(_ text: String?) -> Double? {
        guard let parts = text?.split(separator: "/"), parts.count == 2,
              let n = Double(parts[0]), let d = Double(parts[1]), d > 0, n > 0 else { return nil }
        return n / d
    }
}
