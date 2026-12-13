import AppKit
import Observation
import Testing
@testable import VideoDownloader

private let vendor = URL(filePath: FileManager.default.currentDirectoryPath + "/Vendor/bin",
                         directoryHint: .isDirectory)

private func isolatedDefaults() -> UserDefaults {
    UserDefaults(suiteName: "vd-regression-\(UUID().uuidString)")!
}

@MainActor private func waitFor(_ done: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(90)
    while !done() {
        try #require(ContinuousClock.now < end, "timed out")
        try await Task.sleep(for: .milliseconds(50))
    }
}

@MainActor @Suite(.serialized) struct ConversionRegressions {
    private func ffmpeg(_ arguments: [String]) async throws {
        let result = try await ProcessRunner.capture(vendor.appending(path: "ffmpeg"), ["-y", "-v", "error"] + arguments)
        try #require(result.status == 0, "\(result.stderr)")
    }

    private func convert(_ input: URL, into output: URL,
                         _ change: (inout ConvertOptions) -> Void) async throws -> ConvertJob {
        let locator = ToolLocator(managedRoot: try temporaryFolder(), bundledFolders: [vendor], systemFolders: [])
        let defaults = isolatedDefaults()
        let queue = ConvertQueue(tools: ToolManager(locator: locator, defaults: defaults), defaults: defaults)
        var options = ConvertOptions()
        options.outputDir = output.path
        change(&options)
        queue.stage([input])
        queue.start(options: options)
        let job = try #require(queue.jobs.first)
        try await waitFor { job.state.isFinished }
        return job
    }

    @Test(arguments: [ConvertOperation.resize, .crop, .rotate, .speed, .burnSubtitles, .trim])
    func videoEditsWorkOnWebM(_ operation: ConvertOperation) async throws {
        let folder = try temporaryFolder(), output = try temporaryFolder()
        let source = folder.appending(path: "clip.webm")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc=size=320x240:rate=25:duration=2",
                          "-f", "lavfi", "-i", "sine=duration=2", "-c:v", "libvpx-vp9", "-c:a", "libopus",
                          source.path])
        let subtitles = folder.appending(path: "s.srt")
        try "1\n00:00:00,000 --> 00:00:01,500\nHi\n".write(to: subtitles, atomically: true, encoding: .utf8)
        let job = try await convert(source, into: output) {
            $0.operation = operation
            $0.cropMode = .manual
            $0.cropW = 160
            $0.cropH = 120
            $0.subtitleFile = operation == .burnSubtitles ? subtitles.path : ""
            $0.trimStart = "0.5"
            $0.trimLossless = false
            $0.resizeHeight = 144
        }
        #expect(job.state == .completed, "\(job.log.suffix(4).joined(separator: "\n"))")
    }

    @Test(arguments: [ConvertOperation.trim, .speed]) func audioEditsKeepAudioFiles(_ operation: ConvertOperation) async throws {
        let folder = try temporaryFolder(), output = try temporaryFolder()
        let cover = folder.appending(path: "cover.png"), source = folder.appending(path: "song.mp3")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc=size=300x300:duration=1", "-frames:v", "1", cover.path])
        try await ffmpeg(["-f", "lavfi", "-i", "sine=duration=3", "-i", cover.path, "-map", "0", "-map", "1",
                          "-c:a", "libmp3lame", "-c:v", "png", "-disposition:v", "attached_pic", source.path])
        let job = try await convert(source, into: output) {
            $0.operation = operation
            $0.trimStart = "0.5"
            $0.trimLossless = false
        }
        #expect(job.state == .completed, "\(job.log.suffix(4).joined(separator: "\n"))")
        #expect(job.outputURL?.pathExtension == "mp3")
    }

    @Test func missingFFmpegDoesNotCopyFilesAsIncompatible() async throws {
        let folder = try temporaryFolder(), output = try temporaryFolder()
        let source = folder.appending(path: "a.mp4")
        try Data("x".utf8).write(to: source)
        let locator = ToolLocator(managedRoot: try temporaryFolder(), bundledFolders: [], systemFolders: [])
        let defaults = isolatedDefaults()
        let queue = ConvertQueue(tools: ToolManager(locator: locator, defaults: defaults), defaults: defaults)
        var options = ConvertOptions()
        options.outputDir = output.path
        options.operation = .compatible
        queue.stage([source])
        queue.start(options: options)
        let job = try #require(queue.jobs.first)
        try await waitFor { job.state.isFinished }
        #expect(job.state.isFailure, "\(job.state)")
        #expect(!FileManager.default.fileExists(atPath: output.appending(path: "not compatible").path))
    }

    @Test func impossibleContainerCombinationsAreRefusedUpFront() {
        var options = ConvertOptions()
        options.operation = .transcode
        options.container = .webm
        #expect(options.problem != nil)
        options.videoCodec = .vp9
        options.audioCodec = .opus
        #expect(options.problem == nil)
        options.videoCodec = .prores
        options.container = .mp4
        options.audioCodec = .aac
        #expect(options.problem != nil)
        options.container = .mov
        #expect(options.problem == nil)
    }
}

@Observable @MainActor private final class JobCounter {
    var value = 0
}

@MainActor @Suite struct DockRegressions {
    @Test func dockBadgeFollowsTheRunningJobs() async throws {
        _ = NSApplication.shared
        let counter = JobCounter()
        let indicator = ActivityIndicator()
        indicator.observe { counter.value }
        for value in [2, 3, 0, 1, 0] {
            counter.value = value
            try await waitFor { NSApp.dockTile.badgeLabel == (value > 0 ? "\(value)" : nil) }
        }
    }
}

@MainActor @Suite struct EngineRegressions {
    private func script(_ url: URL, _ body: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test func aRefreshRequestedDuringAScanSeesTheNewFile() async throws {
        let folder = try temporaryFolder()
        let binary = folder.appending(path: "yt-dlp_macos")
        try script(binary, "sleep 1; echo 2026.01.01")
        let locator = ToolLocator(managedRoot: try temporaryFolder(), bundledFolders: [folder], systemFolders: [])
        let manager = ToolManager(locator: locator, defaults: isolatedDefaults())
        let first = Task { await manager.refreshInstalled() }
        try await Task.sleep(for: .milliseconds(400))
        try script(folder.appending(path: "new"), "echo 2026.02.02")
        _ = try FileManager.default.replaceItemAt(binary, withItemAt: folder.appending(path: "new"))
        await manager.refreshInstalled()
        await first.value
        #expect(manager[.ytdlp].installation?.version == "2026.02.02")
    }

    @Test func unfinishedDownloadsAreRemovedAtLaunch() throws {
        let root = try temporaryFolder()
        let leftover = root.appending(path: ".staging-ffmpeg-123", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try Data(count: 1024).write(to: leftover.appending(path: "download-0"))
        _ = ToolManager(locator: ToolLocator(managedRoot: root, bundledFolders: [], systemFolders: []),
                        defaults: isolatedDefaults())
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
    }
}
