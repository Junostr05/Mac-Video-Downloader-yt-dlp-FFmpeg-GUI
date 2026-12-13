import Foundation

struct ReleaseNotes: Identifiable, Equatable, Sendable {
    var version: String
    var items: [String]

    var id: String { version }

    static let all: [ReleaseNotes] = [
        ReleaseNotes(version: "2.0.30", items: [
            String(localized: "Videos that get converted now show an info symbol instead of a warning."),
        ]),
        ReleaseNotes(version: "2.0.29", items: [
            String(localized: "Choosing a codec now shows what each one does."),
            String(localized: "H.264 is one choice now: videos above 1080p are converted and marked."),
        ]),
        ReleaseNotes(version: "2.0.28", items: [
            String(localized: "The app now updates itself: one click downloads the new version, installs it and restarts."),
            String(localized: "After an update, the app shows you what’s new."),
            String(localized: "Apple hardware acceleration for conversions and for converting downloads to H.264."),
            String(localized: "“Convert to H.264” now really fetches the highest resolution, and every codec choice is explained."),
            String(localized: "Converted downloads keep their cover picture and subtitles."),
        ]),
    ]

    static func since(_ previous: String, upTo current: String, in notes: [ReleaseNotes] = all) -> [ReleaseNotes] {
        notes.filter { Version.isNewer($0.version, than: previous) && !Version.isNewer($0.version, than: current) }
    }

    static func afterUpdate(to current: String, defaults: UserDefaults,
                            in notes: [ReleaseNotes] = all) -> [ReleaseNotes] {
        let usedBefore = defaults.object(forKey: "Engines.autoInstall") != nil
        let previous = defaults.string(forKey: "App.lastRunVersion") ?? (usedBefore ? "2.0.27" : current)
        defaults.set(current, forKey: "App.lastRunVersion")
        return since(previous, upTo: current, in: notes)
    }
}
