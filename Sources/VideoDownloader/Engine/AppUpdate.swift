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

    enum Installation: Equatable {
        case downloading(Double)
        case installing
    }

    typealias Download = @Sendable (URL, URL, @escaping @Sendable (Double) -> Void) async throws -> Void

    let currentVersion: String?
    private(set) var available: Release?
    private(set) var installation: Installation?
    private(set) var installError: String?
    var dismissed = false
    var checkAtLaunch: Bool {
        didSet { defaults.set(checkAtLaunch, forKey: "App.checkForUpdates") }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let lookUp: @Sendable () async throws -> URL
    @ObservationIgnored private let installer: AppInstaller?
    @ObservationIgnored private let findPackage: @Sendable (String) async throws -> AppPackage
    @ObservationIgnored private let download: Download

    init(currentVersion: String? = AppUpdate.bundleVersion, defaults: UserDefaults = .standard,
         lookUp: @escaping @Sendable () async throws -> URL = AppUpdate.askGitHub,
         installer: AppInstaller? = AppUpdate.runningApp,
         findPackage: @escaping @Sendable (String) async throws -> AppPackage = AppUpdate.askGitHubForPackage,
         download: @escaping Download = ToolInstaller.download) {
        self.currentVersion = currentVersion
        self.defaults = defaults
        self.lookUp = lookUp
        self.installer = installer
        self.findPackage = findPackage
        self.download = download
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

    nonisolated static var runningApp: AppInstaller? {
        guard Bundle.main.bundleURL.pathExtension == "app", let id = Bundle.main.bundleIdentifier else { return nil }
        return AppInstaller(bundle: Bundle.main.bundleURL, identifier: id)
    }

    nonisolated static func askGitHubForPackage(_ version: String) async throws -> AppPackage {
        guard let url = URL(string: "https://api.github.com/repos/Junostr05/"
            + "Mac-Video-Downloader-yt-dlp-FFmpeg-GUI/releases/tags/v\(version)") else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("VideoDownloader", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw ToolError.failed(String(localized: "Update server answered with status \(status)."))
        }
        return try AppPackage.parse(data, version: version)
    }

    var canInstall: Bool { installer?.canReplace == true }

    func install(isBusy: () -> Bool) async -> Bool {
        guard let release = available, let installer, installer.canReplace, installation == nil else { return false }
        let waitForJobs = String(localized: "Finish running downloads and conversions first.")
        installError = nil
        guard !isBusy() else {
            installError = waitForJobs
            return false
        }
        installation = .downloading(0)
        defer { installation = nil }
        let image = FileManager.default.temporaryDirectory.appending(path: "update-\(UUID().uuidString).dmg")
        defer { try? FileManager.default.removeItem(at: image) }
        do {
            let package = try await findPackage(release.version)
            try await download(package.url, image) { [weak self] fraction in
                Task { @MainActor in self?.showProgress(fraction) }
            }
            guard !isBusy() else { throw ToolError.failed(waitForJobs) }
            installation = .installing
            try await installer.install(image, of: package, version: release.version)
            return true
        } catch {
            installError = error.localizedDescription
            return false
        }
    }

    private func showProgress(_ fraction: Double) {
        if case .downloading = installation { installation = .downloading(fraction) }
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
