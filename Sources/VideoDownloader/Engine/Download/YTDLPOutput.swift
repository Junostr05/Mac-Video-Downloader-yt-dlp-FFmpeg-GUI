import Foundation

/// Typed view of one yt-dlp output line.
enum YTDLPEvent: Equatable {
    struct Progress: Equatable {
        var finished: Bool
        var downloaded: Double?
        var total: Double?
        var speed: Double?
        var eta: Double?
        var formatID: String?
    }
    struct Meta: Equatable, Decodable {
        var title: String?
        var uploader: String?
        var duration: Double?
        var thumbnail: String?
        var height: Int?
        var format_id: String?
    }
    struct Part: Equatable, Decodable {
        var format_id: String
        var filesize: Double?
        var filesize_approx: Double?
        var tbr: Double?
    }

    case progress(Progress)
    case meta(Meta)
    case parts([Part])
    case file(String)
    case alreadyArchived
    case alreadyDownloaded
    case postProcessing(String)
    case error(String)
    case log(String)

    static func parse(_ line: String) -> YTDLPEvent {
        if let payload = payload(line, YTDLPArguments.progressTag) {
            let f = payload.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 6 else { return .log(line) }
            func number(_ s: String) -> Double? { Double(s.trimmingCharacters(in: .whitespaces)) }
            return .progress(Progress(finished: f[0] == "finished", downloaded: number(f[1]),
                                      total: number(f[2]), speed: number(f[3]), eta: number(f[4]),
                                      formatID: f[5] == "NA" ? nil : f[5]))
        }
        if let payload = payload(line, YTDLPArguments.metaTag) {
            return (try? JSONDecoder().decode(Meta.self, from: Data(payload.utf8))).map(YTDLPEvent.meta) ?? .log(line)
        }
        if let payload = payload(line, YTDLPArguments.partsTag) {
            return (try? JSONDecoder().decode([Part].self, from: Data(payload.utf8))).map(YTDLPEvent.parts) ?? .log(line)
        }
        if let payload = payload(line, YTDLPArguments.fileTag) { return .file(payload) }
        if line.hasPrefix("ERROR:") {
            return .error(String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces))
        }
        if line.contains("has already been recorded in the archive") { return .alreadyArchived }
        if line.hasPrefix("[download]") && line.hasSuffix("has already been downloaded") { return .alreadyDownloaded }
        for (marker, name) in [("[Merger]", String(localized: "Merging video and audio")),
                               ("[ExtractAudio]", String(localized: "Extracting audio")),
                               ("[VideoRemuxer]", String(localized: "Repackaging")),
                               ("[EmbedSubtitle]", String(localized: "Embedding subtitles")),
                               ("[EmbedThumbnail]", String(localized: "Embedding cover art")),
                               ("[ThumbnailsConvertor]", String(localized: "Embedding cover art")),
                               ("[Metadata]", String(localized: "Writing metadata")),
                               ("[ModifyChapters]", String(localized: "Removing segments"))] {
            if line.hasPrefix(marker) { return .postProcessing(name) }
        }
        return .log(line)
    }

    private static func payload(_ line: String, _ tag: String) -> String? {
        line.hasPrefix(tag) ? String(line.dropFirst(tag.count)) : nil
    }
}

/// Combines the per-stream progress of a video+audio download into one value
/// that never jumps backwards.
struct StreamProgress: Equatable {
    private var weights: [String: Double] = [:]
    private var fractions: [String: Double] = [:]

    mutating func setParts(_ parts: [YTDLPEvent.Part]) {
        let sizes = parts.map { $0.filesize ?? $0.filesize_approx }
        let rates = parts.map(\.tbr)
        let values: [Double] = sizes.allSatisfy { ($0 ?? 0) > 0 } ? sizes.map { $0! }
            : rates.allSatisfy { ($0 ?? 0) > 0 } ? rates.map { $0! }
            : parts.map { _ in 1 }
        weights = Dictionary(zip(parts.map(\.format_id), values), uniquingKeysWith: +)
        fractions = [:]
    }

    /// Overall fraction, or nil if this line doesn't belong to a media stream.
    mutating func update(formatID: String?, fraction: Double) -> Double? {
        let id = formatID ?? ""
        // Subtitle and thumbnail downloads report progress too; ignore them.
        if weights.count > 1 && weights[id] == nil {
            return id.contains("+") ? fraction : nil
        }
        fractions[id] = max(fractions[id] ?? 0, min(1, fraction))
        if weights.count <= 1 { return fractions[id] }
        let total = weights.values.reduce(0, +)
        return weights.reduce(0) { $0 + $1.value * (fractions[$1.key] ?? 0) } / total
    }
}

/// What the user can do about a failed download.
enum FailureHint: Equatable {
    case updateEngine, signIn, installDeno, none

    static func of(_ message: String) -> FailureHint {
        let m = message.lowercased()
        if m.contains("sign in") || m.contains("login") || m.contains("private video")
            || m.contains("members-only") || m.contains("confirm your age") { return .signIn }
        if m.contains("javascript runtime") || m.contains("js runtime") { return .installDeno }
        if m.contains("http error 403") || m.contains("unable to extract") || m.contains("nsig")
            || m.contains("requested format is not available") || m.contains("please report this issue") {
            return .updateEngine
        }
        return .none
    }
}
