import Foundation
import Observation

@Observable @MainActor
final class AppUpdate {
    struct Release: Equatable, Sendable {
        var version: String
        var page: URL
    }

    enum Outcome: Equatable {
        case newer(Release)
        case upToDate
        case failed(String)
    }

    nonisolated static let latestRelease =
        "https://github.com/Junostr05/Mac-Video-Downloader-yt-dlp-FFmpeg-GUI/releases/latest"

    let currentVersion: String?
    private(set) var available: Release?
    var dismissed = false
    var checkAtLaunch: Bool {
        didSet { defaults.set(checkAtLaunch, forKey: "App.checkForUpdates") }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let lookUp: @Sendable () async throws -> URL

    init(currentVersion: String? = AppUpdate.bundleVersion, defaults: UserDefaults = .standard,
         lookUp: @escaping @Sendable () async throws -> URL = AppUpdate.askGitHub) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.lookUp = lookUp
        checkAtLaunch = defaults.object(forKey: "App.checkForUpdates") as? Bool ?? true
    }

    nonisolated static var bundleVersion: String? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    nonisolated static func askGitHub() async throws -> URL {
        guard let url = URL(string: latestRelease) else { throw URLError(.badURL) }
        return try await OnlineReleaseSource().redirect(from: url)
    }

    @discardableResult
    func check() async -> Outcome {
        guard let currentVersion else { return .upToDate }
        do {
            let page = try await lookUp()
            guard page.pathComponents.dropLast().last == "tag" else { return .upToDate }
            let tag = page.lastPathComponent
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            guard Version.isNewer(version, than: currentVersion) else {
                available = nil
                return .upToDate
            }
            let release = Release(version: version, page: page)
            available = release
            return .newer(release)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
