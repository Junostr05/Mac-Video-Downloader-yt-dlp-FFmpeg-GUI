import Foundation
import Testing
@testable import VideoDownloader

@Suite struct Arguments {
    let tools = ToolPaths(ytdlp: URL(filePath: "/t/yt-dlp"), ffmpeg: URL(filePath: "/t/ffmpeg"),
                          ffprobe: URL(filePath: "/t/ffprobe"), deno: URL(filePath: "/t/deno"))

    private func build(_ change: (inout DownloadOptions) -> Void = { _ in }, url: String = "https://x.com/v") -> [String] {
        var options = DownloadOptions.default
        change(&options)
        return YTDLPArguments.download(url: url, options: options, tools: tools)
    }

    @Test func passesDenoAndEndsOptionsBeforeURL() {
        let a = build(url: "-rf")
        #expect(a.contains("deno:/t/deno"))
        #expect(Array(a.suffix(2)) == ["--", "-rf"])
    }
    @Test func skipsCoverArtWhereItWouldFail() {
        #expect(!build { $0.quality = .audioOnly; $0.audioFormat = .wav }.contains("--embed-thumbnail"))
        #expect(!build { $0.container = .webm }.contains("--embed-thumbnail"))
        #expect(build().contains("--embed-thumbnail"))
    }
    @Test func singleVideoFromAPlaylistLink() {
        #expect(build(url: "https://www.youtube.com/watch?v=a&list=b").contains("--no-playlist"))
        #expect(!build(url: "https://www.youtube.com/playlist?list=b").contains("--no-playlist"))
    }
    @Test func recognisesPlaylistLinks() {
        #expect(MediaProbe.looksLikePlaylist("https://www.youtube.com/@channel/videos"))
        #expect(MediaProbe.looksLikePlaylist("https://www.youtube.com/playlist?list=b"))
        #expect(!MediaProbe.looksLikePlaylist("https://www.youtube.com/watch?v=a&list=b"))
        #expect(!MediaProbe.looksLikePlaylist("https://medium.com/@someone/a-post"))
    }
}

@Suite struct Parsing {
    @Test func progressLine() {
        guard case .progress(let p) = YTDLPEvent.parse("[[DLP]]downloading|50|200|10.5|15|137") else {
            Issue.record("not progress"); return
        }
        #expect(p.downloaded == 50 && p.total == 200 && p.speed == 10.5 && p.formatID == "137")
    }
    @Test func errorsAndFiles() {
        #expect(YTDLPEvent.parse("ERROR: Private video") == .error("Private video"))
        #expect(YTDLPEvent.parse("[[FILE]]/a/b.mp4") == .file("/a/b.mp4"))
        #expect(FailureHint.of("Sign in to confirm your age") == .signIn)
        #expect(FailureHint.of("HTTP Error 403: Forbidden") == .updateEngine)
    }
    @Test func twoStreamsNeverJumpBack() {
        var progress = StreamProgress()
        progress.setParts([.init(format_id: "v", filesize: 90), .init(format_id: "a", filesize: 10)])
        #expect(progress.update(formatID: "v", fraction: 1) == 0.9)
        #expect(progress.update(formatID: "a", fraction: 0) == 0.9)
        #expect(progress.update(formatID: nil, fraction: 0.5) == nil)   // subtitle file
        #expect(progress.update(formatID: "a", fraction: 1) == 1)
    }
    @Test func previewOfAChannelFlattensTabs() throws {
        let json = #"{"_type":"playlist","title":"C","entries":[{"_type":"playlist","entries":[{"url":"https://y/1","title":"One"}]},{"url":"https://y/2"}]}"#
        let preview = try #require(MediaProbe.parse(Data(json.utf8), fallbackTitle: "x"))
        #expect(preview.entries.map(\.url) == ["https://y/1", "https://y/2"])
    }
    @Test func versions() {
        #expect(Tool.ffmpeg.parseVersion("ffmpeg version 9.1-https://www.martin-riedl.de Copyright") == "9.1")
        #expect(Tool.deno.parseVersion("deno 2.9.9 (stable, release, aarch64-apple-darwin)") == "2.9.9")
        #expect(Tool.ytdlp.parseVersion("2026.12.12") == "2026.12.12")
        #expect(Version.isNewer("9.1", than: "7.1"))
        #expect(Version.isNewer("2026.12.12", than: "2026.6.9"))
        #expect(!Version.isNewer("9.1", than: "9.1"))
    }
    @Test func checksumFiles() {
        let hash = String(repeating: "a", count: 64), other = String(repeating: "b", count: 64)
        #expect(ToolInstaller.checksum(for: "yt-dlp_macos", in: "\(other)  yt-dlp\n\(hash)  yt-dlp_macos\n") == hash)
        #expect(ToolInstaller.checksum(for: "ffmpeg.zip", in: "\(hash)\n") == hash)
        #expect(ToolInstaller.checksum(for: "ffmpeg.zip", in: "<html>404</html>") == nil)
    }
    @Test func ffmpegKeepsItsOwnBuildOverHomebrew() {
        func candidate(_ source: ToolSource, _ version: String) -> ToolInstallation {
            ToolInstallation(source: source, executables: [:], version: version)
        }
        let list = [candidate(.bundled, "7.1"), candidate(.system, "9.0")]
        #expect(ToolLocator.choose(.ffmpeg, from: list)?.source == .bundled)
        #expect(ToolLocator.choose(.ytdlp, from: list)?.source == .system)
    }
    @Test func audioCodecMatchesContainer() {
        #expect(FFmpegArguments.audioFor(URL(filePath: "/a.mp3")).contains("libmp3lame"))
        #expect(FFmpegArguments.audioFor(URL(filePath: "/a.flac")).contains("flac"))
        #expect(FFmpegArguments.tempo(4) == "atempo=2.0,atempo=2.0")
    }
    @Test func presetsHaveStableIdentity() {
        #expect(ConvertPreset.builtIns().map(\.id) == ConvertPreset.builtIns().map(\.id))
        #expect(Set(ConvertPreset.builtIns().map(\.id)).count == ConvertPreset.builtIns().count)
    }
}
