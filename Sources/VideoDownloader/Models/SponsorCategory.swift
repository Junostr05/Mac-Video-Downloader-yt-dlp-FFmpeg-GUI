import Foundation

enum SponsorCategory: String, CaseIterable, Identifiable {
    case sponsor, selfpromo, intro, outro, interaction, preview, music_offtopic
    var id: Self { self }

    var label: String {
        switch self {
        case .sponsor:        String(localized: "Sponsorships")
        case .selfpromo:      String(localized: "Self-promotion")
        case .intro:          String(localized: "Intros")
        case .outro:          String(localized: "End cards")
        case .interaction:    String(localized: "Subscribe reminders")
        case .preview:        String(localized: "Previews and recaps")
        case .music_offtopic: String(localized: "Non-music parts of music videos")
        }
    }
}

/// Composes and parses the `*start-end` form of `--download-sections`.
enum ClipRange {
    static func split(_ range: String) -> (start: String, end: String) {
        guard range.hasPrefix("*") else { return ("", "") }
        let parts = range.dropFirst().split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let start = parts.first.map(String.init) ?? ""
        let end = parts.count > 1 ? String(parts[1]) : ""
        return (start == "0" ? "" : start, end == "inf" ? "" : end)
    }

    static func join(_ start: String, _ end: String) -> String {
        if start.isEmpty && end.isEmpty { return "" }
        return "*\(start.isEmpty ? "0" : start)-\(end.isEmpty ? "inf" : end)"
    }
}
