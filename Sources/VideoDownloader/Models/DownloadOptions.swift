import Foundation

enum QualityPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case best
    case p2160
    case p1440
    case p1080
    case p720
    case p480
    case audioOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best:      return String(localized: "Best available")
        case .p2160:     return "2160p (4K)"
        case .p1440:     return "1440p (2K)"
        case .p1080:     return "1080p"
        case .p720:      return "720p"
        case .p480:      return "480p"
        case .audioOnly: return String(localized: "Audio only")
        }
    }

    var heightCap: Int? {
        switch self {
        case .best, .audioOnly: return nil
        case .p2160: return 2160
        case .p1440: return 1440
        case .p1080: return 1080
        case .p720:  return 720
        case .p480:  return 480
        }
    }

    var isAudioOnly: Bool { self == .audioOnly }
}

enum AudioFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case mp3, m4a, opus, flac, wav
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }

    var isLossy: Bool {
        switch self {
        case .mp3, .m4a, .opus: return true
        case .flac, .wav:       return false
        }
    }
}

enum Container: String, CaseIterable, Codable, Identifiable, Sendable {
    case auto, mp4, mov, mkv, webm
    var id: String { rawValue }
    var label: String { self == .auto ? String(localized: "Automatic") : rawValue.uppercased() }
}

enum CodecPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case h264 = "mostCompatible"
    case bestQuality
    case smaller

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let saved = try decoder.singleValueContainer().decode(String.self)
        guard let preset = CodecPreset(rawValue: saved == "forceH264" ? "mostCompatible" : saved) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: saved))
        }
        self = preset
    }

    var label: String {
        switch self {
        case .h264:        "H.264"
        case .bestQuality: String(localized: "Best quality")
        case .smaller:     String(localized: "Smaller file (AV1/VP9)")
        }
    }

    var explanation: String {
        switch self {
        case .h264:
            String(localized: "Plays everywhere. Up to 1080p it is downloaded directly; 1440p, 4K and 8K are converted, which takes longer.")
        case .bestQuality:
            String(localized: "Loads the best picture in whatever format. Some players can’t open it.")
        case .smaller:
            String(localized: "Loads AV1 or VP9: small files that older devices may not play.")
        }
    }
}

enum CookieBrowser: String, CaseIterable, Codable, Identifiable, Sendable {
    case none, safari, chrome, brave, edge, firefox, chromium, opera, vivaldi
    var id: String { rawValue }
    var label: String { self == .none ? String(localized: "None") : rawValue.capitalized }
}

struct DownloadOptions: Codable, Equatable, Sendable {
    var quality: QualityPreset = .best

    var audioFormat: AudioFormat = .mp3
    var audioBitrate: Int? = nil

    var container: Container = .auto
    var codecPreset: CodecPreset = .h264

    var downloadSubs: Bool = false
    var autoSubs: Bool = false
    var subLangs: String = "en"
    var embedSubs: Bool = true

    var embedMetadata: Bool = true
    var embedThumbnail: Bool = true
    var embedChapters: Bool = true

    var sponsorBlockRemove: Bool = false
    var sponsorBlockCategories: String = "sponsor"

    var normalizeAudio: Bool = false
    var webOptimize: Bool = false

    var sectionRange: String = ""

    var outputTemplate: String = "%(title)s [%(id)s].%(ext)s"
    var outputDir: String = NSString(string: "~/Downloads").expandingTildeInPath

    var concurrentFragments: Int = 4
    var rateLimit: String = ""
    var useArchive: Bool = false
    var cookieBrowser: CookieBrowser = .none

    var customFormat: String = ""
    var extraArgs: String = ""

    var hardware: Bool?

    var useHardware: Bool {
        get { hardware ?? false }
        set { hardware = newValue }
    }

    var wantsH264: Bool {
        codecPreset == .h264 && !quality.isAudioOnly && customFormat.isEmpty
    }

    func converts(videoCodec: String?) -> Bool {
        guard wantsH264, let codec = videoCodec?.lowercased(), codec != "none" else { return false }
        return !codec.hasPrefix("avc") && !codec.hasPrefix("h264")
    }

    static let `default` = DownloadOptions()

    var expandedOutputDir: String { (outputDir as NSString).expandingTildeInPath }
}
