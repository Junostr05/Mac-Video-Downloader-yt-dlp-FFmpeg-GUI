import Foundation
import Testing
@testable import VideoDownloader

private let identifier = "com.local.videodownloader.test"

private func run(_ tool: String, _ arguments: [String]) async throws {
    let result = try await ProcessRunner.capture(URL(filePath: tool), arguments)
    try #require(result.status == 0, "\(result.stderr)")
}

private func makeApp(in folder: URL, version: String, identifier id: String = identifier,
                     minimumSystem: String = "15.5") async throws -> URL {
    let app = folder.appending(path: "Video Downloader.app", directoryHint: .isDirectory)
    let macOS = app.appending(path: "Contents/MacOS", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    let plist: NSDictionary = [
        "CFBundleIdentifier": id, "CFBundleExecutable": "VideoDownloader", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version, "LSMinimumSystemVersion": minimumSystem,
    ]
    try plist.write(to: app.appending(path: "Contents/Info.plist"))
    let binary = macOS.appending(path: "VideoDownloader")
    try "#!/bin/sh\necho \(version)\n".write(to: binary, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    try await run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
    return app
}

private func makeImage(version: String, identifier id: String = identifier,
                       minimumSystem: String = "15.5") async throws -> (URL, AppPackage) {
    let root = try temporaryFolder(), image = try temporaryFolder().appending(path: "update.dmg")
    _ = try await makeApp(in: root, version: version, identifier: id, minimumSystem: minimumSystem)
    try await run("/usr/bin/hdiutil", ["create", "-quiet", "-srcfolder", root.path, "-volname", "Update",
                                       "-format", "UDZO", image.path])
    return (image, AppPackage(url: image, sha256: try ToolInstaller.sha256(of: image)))
}

private func installedVersion(_ app: URL) -> String? {
    NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
}

@Suite(.serialized) struct SelfUpdate {
    @Test func replacesTheAppWithTheNewVersion() async throws {
        let app = try await makeApp(in: try temporaryFolder(), version: "2.0.1")
        let (image, package) = try await makeImage(version: "2.0.2")
        let installer = AppInstaller(bundle: app, identifier: identifier)
        #expect(installer.canReplace)
        try await installer.install(image, of: package, version: "2.0.2")
        #expect(installedVersion(app) == "2.0.2")
    }

    enum Problem: CaseIterable { case checksum, otherApp, otherVersion, newerSystem }

    @Test(arguments: Problem.allCases) func aWrongPackageChangesNothing(_ problem: Problem) async throws {
        let app = try await makeApp(in: try temporaryFolder(), version: "2.0.1")
        var (image, package) = try await makeImage(
            version: problem == .otherVersion ? "1.0.0" : "2.0.2",
            identifier: problem == .otherApp ? "com.example.other" : identifier,
            minimumSystem: problem == .newerSystem ? "99.0" : "15.5")
        if problem == .checksum { package.sha256 = String(repeating: "0", count: 64) }
        await #expect(throws: (any Error).self) {
            try await AppInstaller(bundle: app, identifier: identifier)
                .install(image, of: package, version: "2.0.2")
        }
        #expect(installedVersion(app) == "2.0.1")
    }

    @Test func copiesOutsideAnAppFolderAreNotReplaced() throws {
        #expect(!AppInstaller(bundle: try temporaryFolder(), identifier: identifier).canReplace)
        let translocated = URL(filePath: "/private/var/folders/x/AppTranslocation/1/d/Video Downloader.app")
        #expect(!AppInstaller(bundle: translocated, identifier: identifier).canReplace)
    }

    @MainActor private func update(_ app: URL, image: URL, package: AppPackage) -> AppUpdate {
        AppUpdate(currentVersion: "2.0.1", defaults: isolatedDefaults(),
                  lookUp: { URL(string: "https://github.com/x/y/releases/tag/v2.0.2")! },
                  installer: AppInstaller(bundle: app, identifier: identifier),
                  findPackage: { _ in package },
                  download: { _, destination, progress in
                      progress(1)
                      try FileManager.default.copyItem(at: image, to: destination)
                  })
    }

    @MainActor @Test func installsOnlyWhenNothingIsRunning() async throws {
        let app = try await makeApp(in: try temporaryFolder(), version: "2.0.1")
        let (image, package) = try await makeImage(version: "2.0.2")
        let update = update(app, image: image, package: package)
        await update.check()

        #expect(await update.install(isBusy: { true }) == false)
        #expect(installedVersion(app) == "2.0.1")
        #expect(update.installError != nil)

        #expect(await update.install(isBusy: { false }))
        #expect(installedVersion(app) == "2.0.2")
        #expect(update.installError == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["VD_LIVE_VERSION"] != nil))
    func installsThePublishedRelease() async throws {
        let version = try #require(ProcessInfo.processInfo.environment["VD_LIVE_VERSION"])
        let app = try await makeApp(in: try temporaryFolder(), version: "1.0.0",
                                    identifier: "com.local.videodownloader")
        let image = try temporaryFolder().appending(path: "update.dmg")
        let package = try await AppUpdate.askGitHubForPackage(version)
        try await ToolInstaller.download(package.url, to: image) { _ in }
        try await AppInstaller(bundle: app, identifier: "com.local.videodownloader")
            .install(image, of: package, version: version)
        #expect(installedVersion(app) == version)
    }

    @Test func readsThePackageFromTheReleaseDescription() throws {
        let json = """
        {"assets":[{"name":"Video-Downloader-2.0.2.dmg","digest":"sha256:\(String(repeating: "a", count: 64))",
         "browser_download_url":"https://github.com/x/y/releases/download/v2.0.2/Video-Downloader-2.0.2.dmg"}]}
        """
        let package = try AppPackage.parse(Data(json.utf8), version: "2.0.2")
        #expect(package.sha256 == String(repeating: "a", count: 64))
        #expect(throws: (any Error).self) { try AppPackage.parse(Data(json.utf8), version: "2.0.3") }
        let unsigned = json.replacingOccurrences(of: "sha256:", with: "")
        #expect(throws: (any Error).self) { try AppPackage.parse(Data(unsigned.utf8), version: "2.0.2") }
    }
}

@MainActor @Suite struct WhatsNew {
    private let notes = [ReleaseNotes(version: "2.0.30", items: ["c"]),
                         ReleaseNotes(version: "2.0.29", items: ["b"]),
                         ReleaseNotes(version: "2.0.28", items: ["a"])]

    @Test func showsEveryVersionThatWasSkipped() {
        let shown = ReleaseNotes.since("2.0.28", upTo: "2.0.30", in: notes)
        #expect(shown.map(\.version) == ["2.0.30", "2.0.29"])
        #expect(ReleaseNotes.since("2.0.30", upTo: "2.0.30", in: notes).isEmpty)
    }

    @Test func appearsOnceAfterAnUpdateButNotOnAFreshInstall() {
        let fresh = isolatedDefaults()
        #expect(ReleaseNotes.afterUpdate(to: "2.0.28", defaults: fresh, in: notes).isEmpty)

        let existing = isolatedDefaults()
        existing.set(true, forKey: "Engines.autoInstall")
        #expect(ReleaseNotes.afterUpdate(to: "2.0.28", defaults: existing, in: notes).map(\.version) == ["2.0.28"])
        #expect(ReleaseNotes.afterUpdate(to: "2.0.28", defaults: existing, in: notes).isEmpty)
        #expect(ReleaseNotes.afterUpdate(to: "2.0.29", defaults: existing, in: notes).map(\.version) == ["2.0.29"])
    }

    @Test func theAppCarriesNotesNewestFirst() {
        let versions = ReleaseNotes.all.map(\.version)
        #expect(!versions.isEmpty)
        #expect(versions == versions.sorted { Version.isNewer($0, than: $1) })
        #expect(ReleaseNotes.all.allSatisfy { !$0.items.isEmpty })
    }
}
