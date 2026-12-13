import Foundation

/// The command-line engines the app drives.
enum Tool: String, CaseIterable, Identifiable, Sendable, Codable {
    case ytdlp, ffmpeg, deno

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ytdlp: "yt-dlp"
        case .ffmpeg: "FFmpeg"
        case .deno: "Deno"
        }
    }

    var purpose: String {
        switch self {
        case .ytdlp: String(localized: "Loads videos and audio from websites")
        case .ffmpeg: String(localized: "Merges, converts and edits media (includes FFprobe)")
        case .deno: String(localized: "JavaScript runtime that yt-dlp needs for YouTube")
        }
    }

    /// Executable file names; the first one carries the version.
    var executables: [String] {
        switch self {
        case .ytdlp: ["yt-dlp_macos"]
        case .ffmpeg: ["ffmpeg", "ffprobe"]
        case .deno: ["deno"]
        }
    }

    /// Alternative names used by system package managers.
    var systemNames: [String] {
        switch self {
        case .ytdlp: ["yt-dlp"]
        case .ffmpeg: ["ffmpeg", "ffprobe"]
        case .deno: ["deno"]
        }
    }

    var versionArguments: [String] {
        self == .ffmpeg ? ["-version"] : ["--version"]
    }

    /// Extracts the version from the output of `--version` / `-version`.
    func parseVersion(_ output: String) -> String? {
        guard let line = output.split(separator: "\n").first.map(String.init) else { return nil }
        switch self {
        case .ytdlp:
            let value = line.trimmingCharacters(in: .whitespaces)
            return value.wholeMatch(of: /\d{4}\.\d{1,2}\.\d{1,2}(\.\d+)?/) != nil ? value : nil
        case .ffmpeg:
            // "ffmpeg version 9.1-https://… " / "ffmpeg version N-12345-g…"
            guard let match = line.firstMatch(of: /version n?(\d+(\.\d+)*|N-\d+-g[0-9a-f]+)/) else { return nil }
            return String(match.1)
        case .deno:
            guard let match = line.firstMatch(of: /deno (\d+\.\d+\.\d+)/) else { return nil }
            return String(match.1)
        }
    }
}

enum Version {
    /// Numeric, component-wise comparison: "9.1" > "7.1.1", "2026.12.12" > "2026.6.9".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = components(candidate), b = components(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        // Snapshot builds ("N-123-g…") have no comparable release number.
        guard version.first?.isNumber == true else { return [] }
        return version.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }
}

enum ToolSource: String, Sendable {
    case updated, bundled, system

    var label: String {
        switch self {
        case .updated: String(localized: "Updated by this app")
        case .bundled: String(localized: "Included with the app")
        case .system: String(localized: "Installed on this Mac")
        }
    }
}

struct ToolInstallation: Sendable, Equatable {
    var source: ToolSource
    /// Executable name (as in `Tool.executables`) → location.
    var executables: [String: URL]
    var version: String?

    var primary: URL? { executables.values.min { $0.lastPathComponent < $1.lastPathComponent } }
}

/// The resolved executables a job runs with, captured when the job starts.
struct ToolPaths: Sendable {
    var ytdlp: URL?
    var ffmpeg: URL?
    var ffprobe: URL?
    var deno: URL?

    /// Environment for child processes so yt-dlp finds ffmpeg and deno.
    var environment: [String: String] {
        // Deno colours its errors, which would end up as escape codes in the logs.
        var result = ["NO_COLOR": "1"]
        let folders = [ffmpeg, deno].compactMap { $0?.deletingLastPathComponent().path }
        if !folders.isEmpty {
            let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
            result["PATH"] = (folders + [path]).joined(separator: ":")
        }
        return result
    }
}

enum ToolError: LocalizedError, Equatable {
    case missing(Tool)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missing(let tool): String(localized: "\(tool.name) is not installed. Open Settings → Engines to install it.")
        case .failed(let message): message
        }
    }
}
