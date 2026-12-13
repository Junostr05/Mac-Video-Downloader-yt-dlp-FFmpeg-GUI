import Foundation

struct MediaPreview: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var url: String
        var title: String?
    }
    var title: String
    var uploader: String?
    var duration: Double?
    var thumbnail: URL?
    var heights: [Int]
    var convertedHeights: Set<Int> = []
    var entries: [Entry]

    var isPlaylist: Bool { !entries.isEmpty }

    func needsConversion(cap: Int?) -> Bool {
        guard let best = heights.first(where: { $0 <= cap ?? .max }) else { return false }
        return convertedHeights.contains(best)
    }
}

enum MediaProbe {
    static func probe(url: String, options: DownloadOptions, tools: ToolPaths) async throws -> MediaPreview {
        guard let ytdlp = tools.ytdlp else { throw ToolError.missing(.ytdlp) }
        let result = try await ProcessRunner.capture(
            ytdlp, YTDLPArguments.probe(url: url, options: options, tools: tools),
            environment: tools.environment)
        guard result.status == 0, let preview = parse(Data(result.stdout.utf8), fallbackTitle: url) else {
            let message = result.stderr.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
                .map { String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) }
            throw ToolError.failed(message ?? String(localized: "Could not read this link."))
        }
        return preview
    }

    static func parse(_ data: Data, fallbackTitle: String) -> MediaPreview? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var entries: [MediaPreview.Entry] = []
        if json["_type"] as? String == "playlist" {
            entries = flatten(json)
        }
        let formats = json["formats"] as? [[String: Any]] ?? []
        let heights = Set(formats.compactMap { format -> Int? in
            guard format["vcodec"] as? String != "none" else { return nil }
            return format["height"] as? Int
        }).filter { $0 >= 144 }
        var codecs: [Int: [String]] = [:]
        for format in formats {
            guard let height = format["height"] as? Int, let codec = format["vcodec"] as? String,
                  codec != "none" else { continue }
            codecs[height, default: []].append(codec.lowercased())
        }
        let converted = codecs.filter { _, known in
            !known.contains { $0.hasPrefix("avc") || $0.hasPrefix("h264") }
        }.keys
        let thumbnail = (json["thumbnail"] as? String)
            ?? (json["thumbnails"] as? [[String: Any]])?.last?["url"] as? String
        return MediaPreview(
            title: json["title"] as? String ?? fallbackTitle,
            uploader: json["uploader"] as? String ?? json["channel"] as? String,
            duration: json["duration"] as? Double,
            thumbnail: thumbnail.flatMap(URL.init(string:)),
            heights: heights.sorted(by: >),
            convertedHeights: Set(converted),
            entries: entries)
    }

    private static func flatten(_ node: [String: Any]) -> [MediaPreview.Entry] {
        (node["entries"] as? [[String: Any]] ?? []).flatMap { entry -> [MediaPreview.Entry] in
            if entry["_type"] as? String == "playlist" { return flatten(entry) }
            guard let url = (entry["url"] as? String) ?? (entry["webpage_url"] as? String),
                  url.hasPrefix("http") else { return [] }
            return [MediaPreview.Entry(url: url, title: entry["title"] as? String)]
        }
    }

    static func looksLikePlaylist(_ url: String) -> Bool {
        let u = url.lowercased()
        if u.contains("watch?") || u.contains("youtu.be/") { return false }
        if u.contains("/playlist") { return true }
        guard u.contains("youtube.com") else { return false }
        return ["list=", "/channel/", "/@", "/c/", "/user/"].contains(where: u.contains)
    }
}
