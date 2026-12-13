import Foundation
import Testing
@testable import VideoDownloader

private let vendor = URL(filePath: ProcessInfo.processInfo.environment["VD_ENGINES_DIR"]
                             ?? FileManager.default.currentDirectoryPath + "/Vendor/bin",
                         directoryHint: .isDirectory)

private func ffmpeg(_ arguments: [String]) async throws {
    let result = try await ProcessRunner.capture(vendor.appending(path: "ffmpeg"), ["-y", "-v", "error"] + arguments)
    try #require(result.status == 0, "\(result.stderr)")
}

private func streams(_ file: URL) async throws -> [String] {
    let result = try await ProcessRunner.capture(
        vendor.appending(path: "ffprobe"),
        ["-v", "error", "-show_entries", "stream=codec_name,pix_fmt:stream_disposition=attached_pic",
         "-of", "compact=p=0:nk=1", file.path])
    return result.stdout.split(separator: "\n").map(String.init)
}

private let fallbackNotice = "Hardware encoder failed"

@MainActor @Suite(.serialized) struct HardwareConversions {
    private func convert(_ input: URL, _ change: (inout ConvertOptions) -> Void) async throws -> ConvertJob {
        let locator = ToolLocator(managedRoot: try temporaryFolder(), bundledFolders: [vendor], systemFolders: [])
        let defaults = isolatedDefaults()
        let queue = ConvertQueue(tools: ToolManager(locator: locator, defaults: defaults), defaults: defaults)
        var options = ConvertOptions()
        options.outputDir = try temporaryFolder().path
        options.useHardware = true
        change(&options)
        queue.stage([input])
        queue.start(options: options)
        let job = try #require(queue.jobs.first)
        try await waitFor { job.state.isFinished }
        return job
    }

    @Test(arguments: [ConvertOperation.compatible, .trim, .resize, .crop, .rotate, .speed, .burnSubtitles])
    func theVideoChipHandlesTenBitSources(_ operation: ConvertOperation) async throws {
        let folder = try temporaryFolder()
        let source = folder.appending(path: "clip.mkv"), subtitles = folder.appending(path: "s.srt")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=640x360:rate=25:duration=2",
                          "-f", "lavfi", "-i", "sine=duration=2", "-c:v", "libx265", "-pix_fmt", "yuv420p10le",
                          "-c:a", "aac", source.path])
        try "1\n00:00:00,000 --> 00:00:01,500\nHi\n".write(to: subtitles, atomically: true, encoding: .utf8)
        let job = try await convert(source) {
            $0.operation = operation
            $0.cropMode = .manual
            $0.cropW = 321
            $0.cropH = 241
            $0.resizeHeight = 180
            $0.trimStart = "0.5"
            $0.trimLossless = false
            $0.subtitleFile = operation == .burnSubtitles ? subtitles.path : ""
        }
        #expect(job.state == .completed, "\(job.log.suffix(4).joined(separator: "\n"))")
        #expect(!job.log.contains { $0.hasPrefix(fallbackNotice) })
        let output = try #require(job.outputURL)
        #expect(try await streams(output).contains { $0.hasPrefix("h264|yuv420p|") })
    }

    @Test func tooWideForTheVideoChipFallsBackToTheProcessor() async throws {
        let source = try temporaryFolder().appending(path: "wide.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=4608x256:rate=25:duration=0.4",
                          "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", source.path])
        let job = try await convert(source) {
            $0.operation = .rotate
            $0.rotate = .flipH
        }
        #expect(job.state == .completed, "\(job.log.suffix(4).joined(separator: "\n"))")
        #expect(job.log.contains { $0.hasPrefix(fallbackNotice) })
    }
}

@MainActor @Suite(.serialized) struct H264Downloads {
    private func download(named name: String, video: String) async throws -> URL {
        let folder = try temporaryFolder()
        let cover = folder.appending(path: "cover.jpg"), subtitles = folder.appending(path: "s.srt")
        let file = folder.appending(path: name)
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc=size=320x180:duration=1", "-frames:v", "1", cover.path])
        try "1\n00:00:00,000 --> 00:00:01,000\nHi\n".write(to: subtitles, atomically: true, encoding: .utf8)
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=size=640x360:rate=25:duration=2",
                          "-f", "lavfi", "-i", "sine=duration=2", "-i", subtitles.path, "-i", cover.path,
                          "-map", "0", "-map", "1", "-map", "2", "-map", "3",
                          "-c:v:0", video, "-pix_fmt:v:0", "yuv420p", "-c:v:1", "copy", "-disposition:v:1",
                          "attached_pic", "-c:a", "libopus", "-c:s", "mov_text", file.path])
        return file
    }

    private func process(_ file: URL, _ change: (inout DownloadOptions) -> Void) async throws -> (URL, [String]) {
        var options = DownloadOptions()
        options.codecPreset = .forceH264
        change(&options)
        var log: [String] = []
        let paths = ToolPaths(ffmpeg: vendor.appending(path: "ffmpeg"), ffprobe: vendor.appending(path: "ffprobe"))
        let result = try await DownloadPostProcessor.run(
            file: file, options: options, paths: paths,
            runner: FFmpegRunner(ffmpeg: vendor.appending(path: "ffmpeg")),
            onTemporary: { _ in }, onStage: { _ in }, onProgress: { _ in }, onLog: { log.append($0) })
        return (result, log)
    }

    @Test(arguments: [(Container.auto, true), (.auto, false), (.mkv, true), (.mov, true)])
    func conversionKeepsCoverAndSubtitles(_ container: Container, hardware: Bool) async throws {
        let file = try await download(named: "v.mp4", video: "libvpx-vp9")
        let (result, log) = try await process(file) {
            $0.container = container
            $0.useHardware = hardware
        }
        #expect(result.pathExtension == (container == .auto ? "mp4" : container.rawValue))
        #expect(!log.contains { $0.hasPrefix(fallbackNotice) })
        let found = try await streams(result)
        #expect(found.contains { $0.hasPrefix("h264|yuv420p|0") }, "\(found)")
        #expect(found.contains { $0.hasPrefix("mjpeg|") && $0.hasSuffix("|1") }, "cover lost: \(found)")
        #expect(found.contains { $0.hasPrefix("mov_text|") || $0.hasPrefix("subrip|") }, "subtitles lost: \(found)")
    }

    @Test func h264InTheWrongContainerIsOnlyRewrapped() async throws {
        let file = try await download(named: "v.mp4", video: "libx264")
        let (result, _) = try await process(file) { $0.container = .mkv }
        #expect(result.pathExtension == "mkv")
        #expect(try await streams(result).contains { $0.hasPrefix("h264|") })
    }

    @Test func convertingAsksForTheHighestResolution() {
        var options = DownloadOptions()
        options.codecPreset = .forceH264
        options.container = .webm
        let arguments = YTDLPArguments.download(
            url: "https://example.com/v", options: options, tools: ToolPaths())
        #expect(arguments.contains("bestvideo+bestaudio/best/best"))
        #expect(arguments.contains("res,fps,+hdr,vcodec:h264,acodec:m4a"))
        #expect(!arguments.contains("--remux-video"))
    }

    @Test func savedDownloadsWithoutTheNewSettingStillLoad() throws {
        let data = try JSONEncoder().encode(DownloadOptions())
        #expect(!String(decoding: data, as: UTF8.self).contains("hardware"))
        #expect(try JSONDecoder().decode(DownloadOptions.self, from: data).useHardware == false)
    }
}
