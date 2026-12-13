import Foundation

/// Quality / track selection preset. The single source of truth for "what to grab".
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

    /// Max height cap used inside the yt-dlp format string (nil = no cap).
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

    /// Lossy formats have a meaningful bitrate; FLAC/WAV are lossless so bitrate
    /// selection doesn't apply to them.
    var isLossy: Bool {
        switch self {
        case .mp3, .m4a, .opus: return true
        case .flac, .wav:       return false
        }
    }
}

/// Preferred output container for video. `.auto` lets yt-dlp choose / merge natively.
enum Container: String, CaseIterable, Codable, Identifiable, Sendable {
    case auto, mp4, mov, mkv, webm
    var id: String { rawValue }
    var label: String { self == .auto ? String(localized: "Automatic") : rawValue.uppercased() }
}

/// Which video/audio codecs to prefer. Independent of resolution — picks *how* the
/// chosen resolution is encoded, trading compatibility vs. file size vs. quality.
enum CodecPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case mostCompatible    // H.264 + AAC, no re-encode — plays in QuickTime/iOS/everywhere
    case bestQuality       // highest-bitrate streams regardless of codec
    case smaller           // prefer AV1/VP9 — smaller files, modern players only
    case forceH264         // re-encode to H.264/AAC MP4 — guaranteed playback, slow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mostCompatible: return String(localized: "Most compatible (H.264)")
        case .bestQuality:    return String(localized: "Best quality (any codec)")
        case .smaller:        return String(localized: "Smaller file (AV1/VP9)")
        case .forceH264:      return String(localized: "Always H.264 (re-encode, slow)")
        }
    }
}

/// Browser to pull cookies from (for age-restricted / private / members content).
enum CookieBrowser: String, CaseIterable, Codable, Identifiable, Sendable {
    case none, safari, chrome, brave, edge, firefox, chromium, opera, vivaldi
    var id: String { rawValue }
    var label: String { self == .none ? String(localized: "None") : rawValue.capitalized }
}

/// All download configuration. Pure data — `ArgumentsBuilder` turns it into yt-dlp args.
struct DownloadOptions: Codable, Equatable, Sendable {
    var quality: QualityPreset = .best

    // Audio extraction
    var audioFormat: AudioFormat = .mp3
    var audioBitrate: Int? = nil          // kbps; nil = best/source

    // Video container & codec preference
    var container: Container = .auto
    var codecPreset: CodecPreset = .mostCompatible

    // Subtitles
    var downloadSubs: Bool = false
    var autoSubs: Bool = false
    var subLangs: String = "en"           // comma list, or "all"
    var embedSubs: Bool = true

    // Metadata / chapters / thumbnail
    var embedMetadata: Bool = true
    var embedThumbnail: Bool = true
    var embedChapters: Bool = true

    // SponsorBlock
    var sponsorBlockRemove: Bool = false
    var sponsorBlockCategories: String = "sponsor"   // comma list

    // ffmpeg post-processing
    var normalizeAudio: Bool = false                 // EBU R128 loudnorm
    var webOptimize: Bool = false                    // +faststart (mp4/mov)

    // Sections / clip
    var sectionRange: String = ""         // e.g. "*00:01:00-00:02:30" (empty = full)

    // Output
    var outputTemplate: String = "%(title)s [%(id)s].%(ext)s"
    var outputDir: String = NSString(string: "~/Downloads").expandingTildeInPath

    // Network / behavior
    var concurrentFragments: Int = 4
    var rateLimit: String = ""            // e.g. "2M" (empty = unlimited)
    var useArchive: Bool = false
    var cookieBrowser: CookieBrowser = .none

    // Power user
    var customFormat: String = ""         // overrides quality if non-empty
    var extraArgs: String = ""            // raw extra flags, space-split

    static let `default` = DownloadOptions()

    var expandedOutputDir: String { (outputDir as NSString).expandingTildeInPath }
}
