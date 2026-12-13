import Foundation
import Testing
@testable import VideoDownloader

@Suite struct CodecChoice {
    private func arguments(_ change: (inout DownloadOptions) -> Void) -> [String] {
        var options = DownloadOptions()
        change(&options)
        return YTDLPArguments.download(url: "https://example.com/v", options: options, tools: ToolPaths())
    }

    @Test func thereIsOneH264ChoiceAndOldSettingsKeepWorking() throws {
        #expect(CodecPreset.allCases == [.h264, .bestQuality, .smaller])
        for old in ["mostCompatible", "forceH264"] {
            #expect(try JSONDecoder().decode(CodecPreset.self, from: Data("\"\(old)\"".utf8)) == .h264)
        }
        var saved = DownloadOptions()
        saved.codecPreset = .smaller
        let data = try JSONEncoder().encode(saved)
        let old = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"smaller\"", with: "\"forceH264\"")
        #expect(try JSONDecoder().decode(DownloadOptions.self, from: Data(old.utf8)).codecPreset == .h264)
    }

    @Test func h264AsksForTheHighestResolutionAndIgnoresWebM() {
        let automatic = arguments { $0.container = .webm }
        #expect(automatic.contains("res,fps,+hdr,vcodec:h264,acodec:m4a"))
        #expect(!automatic.contains { $0.contains("ext=webm") })
        let capped = arguments { $0.quality = .p1080 }
        #expect(capped.contains("bestvideo[height<=1080]+bestaudio/best[height<=1080]/best"))
    }

    @Test func onlyOtherCodecsNeedConverting() {
        var options = DownloadOptions()
        #expect(options.converts(videoCodec: "vp09.00.50.08"))
        #expect(options.converts(videoCodec: "av01.0.12M.08"))
        #expect(!options.converts(videoCodec: "avc1.640028"))
        #expect(!options.converts(videoCodec: "h264"))
        #expect(!options.converts(videoCodec: "none"))
        #expect(!options.converts(videoCodec: nil))
        options.customFormat = "bv*+ba"
        #expect(!options.converts(videoCodec: "vp9"))
        options.customFormat = ""
        options.codecPreset = .bestQuality
        #expect(!options.converts(videoCodec: "vp9"))
        options.codecPreset = .h264
        options.quality = .audioOnly
        #expect(!options.converts(videoCodec: "vp9"))
    }

    @Test func thePreviewKnowsWhichResolutionsAreConverted() throws {
        let json = """
        {"title":"t","formats":[
          {"height":2160,"vcodec":"vp09.00.50.08"},{"height":1440,"vcodec":"av01.0.12M.08"},
          {"height":1080,"vcodec":"vp09.00.40.08"},{"height":1080,"vcodec":"avc1.640028"},
          {"height":720,"vcodec":"avc1.4d401f"},{"height":480},{"vcodec":"none"}]}
        """
        let media = try #require(MediaProbe.parse(Data(json.utf8), fallbackTitle: "x"))
        #expect(media.needsConversion(cap: nil))
        #expect(media.needsConversion(cap: 2160))
        #expect(media.needsConversion(cap: 1440))
        #expect(!media.needsConversion(cap: 1080))
        #expect(!media.needsConversion(cap: 480))
    }

    @MainActor @Test func theMarkIsRemembered() throws {
        let job = DownloadJob(url: "u", options: DownloadOptions())
        job.converts = true
        job.state = .completed
        let data = try JSONEncoder().encode(job.record)
        #expect(DownloadJob(record: try JSONDecoder().decode(DownloadJob.Record.self, from: data)).converts == true)
    }
}
