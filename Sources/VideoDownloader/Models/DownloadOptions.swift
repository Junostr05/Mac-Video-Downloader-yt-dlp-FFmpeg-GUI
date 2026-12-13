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
    case mostCompatible
    case bestQuality
    case smaller
    case forceH264

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mostCompatible: return String(localized: "Most compatible (H.264)")
        case .bestQuality:    return String(localized: "Best quality (any codec)")
        case .smaller:        return String(localized: "Smaller file (AV1/VP9)")
        case .forceH264:      return String(localized: "Convert to H.264")
        }
    }

    var explanation: String {
        switch self {
        case .mostCompatible:
            String(localized: "Loads H.264, which plays everywhere. YouTube offers it only up to 1080p.")
        case .bestQuality:
            String(localized: "Loads the best picture in whatever format. Some players can’t open it.")
        case .smaller:
            String(localized: "Loads AV1 or VP9: small files that older devices may not play.")
        case .forceH264:
            String(localized: "Loads the highest resolution, then converts it to H.264. Even 4K plays everywhere, but it takes longer.")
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
    var codecPreset: CodecPreset = .mostCompatible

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

    static let `default` = DownloadOptions()

    var expandedOutputDir: String { (outputDir as NSString).expandingTildeInPath }
}
