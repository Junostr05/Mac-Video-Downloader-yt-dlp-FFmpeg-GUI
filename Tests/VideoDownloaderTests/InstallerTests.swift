import CryptoKit
import Foundation
import Testing
@testable import VideoDownloader

/// Exercises the real download → verify → swap pipeline with `file:` URLs and a
/// stand-in binary, so nothing is fetched from the internet.
@Suite struct Installing {
    private func release(in folder: URL, version: String, reports: String? = nil,
                         corruptChecksum: Bool = false) throws -> ToolRelease {
        let binary = folder.appending(path: "yt-dlp_macos.src-\(UUID().uuidString)")
        try "#!/bin/sh\necho \(reports ?? version)\n".write(to: binary, atomically: true, encoding: .utf8)
        var hash = try ToolInstaller.sha256(of: binary)
        if corruptChecksum { hash = String(repeating: "0", count: 64) }
        let sums = folder.appending(path: "SUMS-\(UUID().uuidString)")
        try "\(hash)  yt-dlp_macos\n".write(to: sums, atomically: true, encoding: .utf8)
        return ToolRelease(version: version, assets: [ReleaseAsset(
            executable: "yt-dlp_macos", url: binary, checksumURL: sums, checksumName: "yt-dlp_macos", isZip: false)])
    }

    private func setUp() throws -> (URL, ToolLocator, ToolInstaller) {
        let folder = try temporaryFolder()
        let locator = ToolLocator(managedRoot: folder.appending(path: "Engines"), bundledFolders: [], systemFolders: [])
        return (folder, locator, ToolInstaller(locator: locator))
    }

    private func installedVersion(_ locator: ToolLocator) async throws -> String? {
        guard let url = locator.installations(of: .ytdlp).first?.executables["yt-dlp_macos"] else { return nil }
        return Tool.ytdlp.parseVersion(try await ProcessRunner.capture(url, ["--version"]).stdout)
    }

    @Test func installsAndReplaces() async throws {
        let (folder, locator, installer) = try setUp()
        try installer.activate(try await installer.stage(.ytdlp, release: release(in: folder, version: "2026.01.01")) { _ in })
        #expect(try await installedVersion(locator) == "2026.01.01")
        try installer.activate(try await installer.stage(.ytdlp, release: release(in: folder, version: "2026.02.02")) { _ in })
        #expect(try await installedVersion(locator) == "2026.02.02")
        #expect(try FileManager.default.contentsOfDirectory(atPath: locator.managedRoot.path) == ["ytdlp"])
    }

    @Test(arguments: [true, false]) func brokenDownloadKeepsTheOldVersion(badChecksum: Bool) async throws {
        let (folder, locator, installer) = try setUp()
        try installer.activate(try await installer.stage(.ytdlp, release: release(in: folder, version: "2026.01.01")) { _ in })
        // Either tampered content, or a binary that doesn't report the promised version.
        let bad = try release(in: folder, version: "2026.03.03",
                              reports: badChecksum ? nil : "garbage", corruptChecksum: badChecksum)
        await #expect(throws: (any Error).self) {
            _ = try await installer.stage(.ytdlp, release: bad) { _ in }
        }
        #expect(try await installedVersion(locator) == "2026.01.01")
        #expect(try FileManager.default.contentsOfDirectory(atPath: locator.managedRoot.path) == ["ytdlp"])
    }

    /// FFmpeg arrives as two zip archives that must be swapped in together.
    @Test func installsZippedPairTogetherOrNotAtAll() async throws {
        let (folder, locator, installer) = try setUp()
        func asset(_ name: String, version: String) async throws -> ReleaseAsset {
            let source = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            let binary = source.appending(path: name)
            try "#!/bin/sh\necho '\(name) version \(version)-test'\n".write(to: binary, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
            let zip = folder.appending(path: "\(UUID().uuidString).zip")
            let packed = try await ProcessRunner.capture(URL(filePath: "/usr/bin/ditto"),
                                                         ["-c", "-k", binary.path, zip.path])
            try #require(packed.status == 0)
            let sums = folder.appending(path: "\(UUID().uuidString).sha256")
            try "\(try ToolInstaller.sha256(of: zip))  \(name).zip\n".write(to: sums, atomically: true, encoding: .utf8)
            return ReleaseAsset(executable: name, url: zip, checksumURL: sums, checksumName: "\(name).zip", isZip: true)
        }
        let good = ToolRelease(version: "9.1", assets: [try await asset("ffmpeg", version: "9.1"),
                                                         try await asset("ffprobe", version: "9.1")])
        try installer.activate(try await installer.stage(.ffmpeg, release: good) { _ in })
        let installed = try #require(locator.installations(of: .ffmpeg).first)
        #expect(Set(installed.executables.keys) == ["ffmpeg", "ffprobe"])

        // Second asset is missing: the pair that works must stay untouched.
        var broken = ToolRelease(version: "9.2", assets: [try await asset("ffmpeg", version: "9.2"),
                                                           try await asset("ffprobe", version: "9.2")])
        broken.assets[1].url = folder.appending(path: "gone.zip")
        await #expect(throws: (any Error).self) { _ = try await installer.stage(.ffmpeg, release: broken) { _ in } }
        let ffmpeg = try #require(installed.executables["ffmpeg"])
        #expect(Tool.ffmpeg.parseVersion(try await ProcessRunner.capture(ffmpeg, ["-version"]).stdout) == "9.1")
    }

    /// Every answer must end up at the engine it was asked for, in any order.
    @MainActor @Test func eachEngineGetsItsOwnAnswer() async throws {
        let (_, locator, _) = try setUp()
        struct PerTool: ReleaseSource {
            func latest(of tool: Tool) async throws -> ToolRelease {
                let (version, delay) = switch tool {
                case .ytdlp: ("2026.12.12", 10)
                case .ffmpeg: ("9.1", 60)
                case .deno: ("2.9.9", 30)
                }
                try await Task.sleep(for: .milliseconds(delay))
                return ToolRelease(version: version, assets: [])
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "vd-\(UUID().uuidString)"))
        let manager = ToolManager(locator: locator, source: PerTool(), defaults: defaults)
        await manager.checkForUpdates()
        #expect(manager[.ytdlp].latest?.version == "2026.12.12")
        #expect(manager[.ffmpeg].latest?.version == "9.1")
        #expect(manager[.deno].latest?.version == "2.9.9")
        #expect(!manager.isWorking)
    }

    @MainActor @Test(arguments: [true, false]) func firstLaunchQuestion(automatic: Bool) async throws {
        let (folder, locator, _) = try setUp()
        struct OnlyYTDLP: ReleaseSource {
            var value: ToolRelease
            func latest(of tool: Tool) async throws -> ToolRelease {
                guard tool == .ytdlp else { throw ToolError.failed("offline") }
                return value
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "vd-\(UUID().uuidString)"))
        let source = OnlyYTDLP(value: try release(in: folder, version: "2026.05.05"))
        let manager = ToolManager(locator: locator, source: source, defaults: defaults)
        #expect(manager.needsAutoInstallChoice)
        await manager.checkForUpdates()
        #expect(manager[.ytdlp].installation == nil, "nothing is installed before the answer")

        await manager.chooseAutoInstall(automatic)
        #expect(!manager.needsAutoInstallChoice)
        #expect((manager[.ytdlp].installation != nil) == automatic)
        // Never asked a second time.
        #expect(!ToolManager(locator: locator, source: source, defaults: defaults).needsAutoInstallChoice)
    }

    @MainActor @Test func managerReportsUpdatesAndInstalls() async throws {
        let (folder, locator, _) = try setUp()
        let available = try release(in: folder, version: "2026.05.05")
        struct Fixed: ReleaseSource {
            var value: ToolRelease
            func latest(of tool: Tool) async throws -> ToolRelease {
                guard tool == .ytdlp else { throw ToolError.failed("offline") }
                return value
            }
        }
        let defaults = try #require(UserDefaults(suiteName: "vd-\(UUID().uuidString)"))
        let manager = ToolManager(locator: locator, source: Fixed(value: available), defaults: defaults)
        await manager.checkForUpdates()
        #expect(manager.hasUpdate(.ytdlp))
        #expect(manager[.deno].error == "offline")
        await manager.install(.ytdlp)
        #expect(manager[.ytdlp].installation?.version == "2026.05.05")
        #expect(manager[.ytdlp].installation?.source == .updated)
        #expect(!manager.hasUpdate(.ytdlp))
        // It is the only copy, so reverting must not delete it.
        await manager.revert(.ytdlp)
        #expect(manager[.ytdlp].installation?.version == "2026.05.05")
    }
}
