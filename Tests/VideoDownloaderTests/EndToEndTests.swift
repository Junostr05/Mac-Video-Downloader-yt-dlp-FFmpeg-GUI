import Foundation
import Testing
@testable import VideoDownloader

/// Real runs of the bundled engines against generated media and a local web server.
/// `VD_ENGINES_DIR=<the app's Engines folder>` runs them against downloaded updates
/// instead of the bundled binaries.
private let vendorFolder = URL(filePath: FileManager.default.currentDirectoryPath + "/Vendor/bin",
                               directoryHint: .isDirectory)
private let updatesFolder = ProcessInfo.processInfo.environment["VD_ENGINES_DIR"]
    .map { URL(filePath: $0, directoryHint: .isDirectory) }

@MainActor @Suite(.serialized, .enabled(if: FileManager.default.isExecutableFile(
    atPath: vendorFolder.appending(path: "ffmpeg").path)))
struct EndToEnd {
    let defaults = UserDefaults(suiteName: "vd-e2e-\(UUID().uuidString)")!
    let ffmpeg = vendorFolder.appending(path: "ffmpeg")

    private func makeClip(_ url: URL, seconds: Int = 2, size: String = "321x241") async throws {
        let result = try await ProcessRunner.capture(ffmpeg, [
            "-y", "-f", "lavfi", "-i", "testsrc=size=\(size):rate=25:duration=\(seconds)",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)",
            "-c:v", "mpeg4", "-c:a", "aac", "-shortest", url.path])
        try #require(result.status == 0, "\(result.stderr)")
    }

    private func manager() throws -> ToolManager {
        let locator = ToolLocator(managedRoot: try updatesFolder ?? temporaryFolder(),
                                  bundledFolders: [vendorFolder], systemFolders: [])
        return ToolManager(locator: locator, defaults: defaults)
    }

    private func wait(_ what: String, timeout: Duration = .seconds(90), until done: () -> Bool) async throws {
        let end = ContinuousClock.now + timeout
        while !done() {
            try #require(ContinuousClock.now < end, "timed out waiting for \(what)")
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test func downloadsFromAWebServerAndPostProcesses() async throws {
        let site = try temporaryFolder(), output = try temporaryFolder()
        try await makeClip(site.appending(path: "My Clip.mp4"), size: "320x240")

        let server = ChildProcess(executable: URL(filePath: "/usr/bin/python3"),
            arguments: ["-I", "-u", "-m", "http.server", "0", "--bind", "127.0.0.1", "--directory", site.path])
        try server.start()
        defer { server.terminate() }
        var port: String?
        for await line in server.output {
            if let match = line.text.firstMatch(of: /port (\d+)/) { port = String(match.1); break }
        }

        let history = output.appending(path: "history.json")
        let queue = DownloadQueue(tools: try manager(), historyURL: history, defaults: defaults)
        var options = DownloadOptions.default
        options.outputDir = output.path
        options.codecPreset = .forceH264      // source is MPEG-4: must be re-encoded
        options.normalizeAudio = true
        options.webOptimize = true
        let url = "http://127.0.0.1:\(try #require(port))/My%20Clip.mp4"
        let job = try #require(queue.add(url: url, options: options))
        #expect(queue.add(url: url, options: options) == nil, "duplicate must be rejected")

        try await wait("download") { job.state.isFinished }
        if let updatesFolder {
            let used = await (try manager()).readyPaths()
            #expect([used.ytdlp, used.ffmpeg].allSatisfy { $0?.path.hasPrefix(updatesFolder.path) == true })
        }
        #expect(job.state == .completed, "\(job.log.suffix(15).joined(separator: "\n"))")
        let file = try #require(job.existingFile)
        #expect(job.title == "My Clip")
        #expect(job.size > 0)
        let info = try #require(await FFprobe.probe(file, ffprobe: ffmpeg.deletingLastPathComponent().appending(path: "ffprobe")))
        #expect(info.videoCodec == "h264")
        #expect(info.audioCodec == "aac")
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).allSatisfy { !$0.contains(".part") })

        queue.shutdown()
        let restored = DownloadQueue(tools: try manager(), historyURL: history, defaults: defaults)
        #expect(restored.jobs.map(\.title) == ["My Clip"])
        #expect(restored.jobs.first?.state == .completed)
    }

    @Test func convertsWithoutOverwriting() async throws {
        let folder = try temporaryFolder(), output = try temporaryFolder()
        let source = folder.appending(path: "it's a clip.mp4")
        try await makeClip(source)                       // odd dimensions on purpose
        let queue = ConvertQueue(tools: try manager(), defaults: defaults)

        func convert(_ change: (inout ConvertOptions) -> Void) async throws -> ConvertJob {
            var options = ConvertOptions()
            options.outputDir = output.path
            change(&options)
            queue.stage([source])
            queue.start(options: options)
            let job = try #require(queue.jobs.last)
            try await wait(options.operation.rawValue) { job.state.isFinished }
            #expect(job.state == .completed, "\(options.operation.rawValue): \(job.log.suffix(8).joined(separator: "\n"))")
            return job
        }

        let first = try await convert { $0.operation = .compatible }
        let second = try await convert { $0.operation = .compatible }
        #expect(first.outputPath != second.outputPath)

        for operation in [ConvertOperation.transcode, .trim, .resize, .rotate, .speed, .extractAudio,
                          .normalizeAudio, .gain, .fade, .downmix, .removeSilence, .gif, .posterFrame,
                          .contactSheet, .custom] {
            _ = try await convert {
                $0.operation = operation
                $0.trimStart = "0.5"
                $0.gainDB = -3
                $0.fadeInSec = 0.5
                $0.fadeOutSec = 0.5
                $0.posterTime = "1"
                $0.customArgs = "-c copy"
                $0.speedFactor = 2
            }
        }
        _ = try await convert { $0.operation = .extractAudio; $0.audioCodec = .mp3 }

        let subtitles = folder.appending(path: "o'brien: subs.srt")
        try "1\n00:00:00,000 --> 00:00:01,500\nHello\n".write(to: subtitles, atomically: true, encoding: .utf8)
        _ = try await convert { $0.operation = .burnSubtitles; $0.subtitleFile = subtitles.path }
        _ = try await convert { $0.operation = .softSubtitles; $0.subtitleFile = subtitles.path }

        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).allSatisfy { !$0.hasPrefix(".") })
    }

    @Test func onlyFilesThatFitTheActionAreQueued() async throws {
        let folder = try temporaryFolder()
        let video = folder.appending(path: "a.mp4"), image = folder.appending(path: "b.png")
        try Data().write(to: video)
        try Data().write(to: image)
        let queue = ConvertQueue(tools: try manager(), defaults: defaults)
        var options = ConvertOptions()
        options.outputDir = folder.path
        options.operation = .transcode
        queue.stage([video, image])
        queue.start(options: options)
        #expect(queue.jobs.map(\.input.lastPathComponent) == ["a.mp4"])
        #expect(queue.staged.map(\.url.lastPathComponent) == ["b.png"])
        queue.cancelAll()
    }

    @Test func aBatchKeepsItsOrder() throws {
        let queue = DownloadQueue(tools: try manager(), historyURL: nil, defaults: defaults)
        queue.pause()
        queue.add(url: "https://a/0", options: .default)
        let added = queue.add([("https://a/1", nil), ("https://a/2", nil), ("https://a/1", nil), ("https://a/0", nil)],
                              options: .default)
        #expect(added.map(\.url) == ["https://a/1", "https://a/2"])
        #expect(queue.jobs.map(\.url) == ["https://a/1", "https://a/2", "https://a/0"])
        #expect(queue.jobs.sorted { $0.added < $1.added }.map(\.url) == ["https://a/0", "https://a/1", "https://a/2"])
    }

    @Test func brokenFileInABatchIsCopiedNotLost() async throws {
        let folder = try temporaryFolder(), output = try temporaryFolder()
        let broken = folder.appending(path: "broken.mp4")
        try Data("not a video".utf8).write(to: broken)
        let queue = ConvertQueue(tools: try manager(), defaults: defaults)
        var options = ConvertOptions()
        options.outputDir = output.path
        options.operation = .compatible
        queue.stage([broken])
        queue.start(options: options)
        let job = try #require(queue.jobs.first)
        try await wait("fallback") { job.state.isFinished }
        guard case .skipped = job.state else { Issue.record("\(job.state)"); return }
        #expect(FileManager.default.fileExists(atPath: output.appending(path: "not compatible/broken.mp4").path))
    }

    @Test(.timeLimit(.minutes(2))) func hundredsOfShortProcessesAllFinish() async throws {
        try await withThrowingTaskGroup(of: String.self) { group in
            for index in 0..<400 {
                group.addTask { try await ProcessRunner.capture(URL(filePath: "/bin/echo"), ["\(index)"]).stdout }
            }
            var results = Set<String>()
            for try await output in group { results.insert(output) }
            #expect(results.count == 400)
        }
    }

    @Test func cancellingStopsGrandchildren() async throws {
        let marker = try temporaryFolder().appending(path: "pid")
        let child = ChildProcess(executable: URL(filePath: "/bin/sh"),
                                 arguments: ["-c", "sleep 60 & echo $! > '\(marker.path)'; wait"])
        try child.start()
        try await wait("pid file") { (try? String(contentsOf: marker, encoding: .utf8))?.hasSuffix("\n") == true }
        let text = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let grandchild = try #require(pid_t(text))
        child.terminate()
        _ = await child.wait()
        try await wait("grandchild to exit", timeout: .seconds(5)) { kill(grandchild, 0) != 0 }
    }
}
