import Foundation
import Testing
@testable import VideoDownloader

@Suite struct LinkExtraction {
    @Test func findsSeveralAndGluedLinks() {
        #expect(LinkExtractor.links(in: "see <https://a.com/1>, https://b.com/2https://c.com/3")
                == ["https://a.com/1", "https://b.com/2", "https://c.com/3"])
    }
    @Test func keepsNestedURLInQueryTogether() {
        #expect(LinkExtractor.links(in: "https://a.com/r?u=https://b.com/x") == ["https://a.com/r?u=https://b.com/x"])
    }
    @Test func addsSchemeAndRemovesDuplicates() {
        #expect(LinkExtractor.links(in: "youtu.be/abc youtu.be/abc www.example.org")
                == ["https://youtu.be/abc", "https://www.example.org"])
    }
    @Test func ignoresProseAndFileNames() {
        #expect(LinkExtractor.links(in: "movie.mp4 e.g. hello world 3.14") == [])
    }
}

@Suite struct TextHelpers {
    @Test func splitsQuotedArguments() {
        #expect(CommandLineText.split(#"--proxy "http://a b" -x 'it''s' a\ b """#)
                == ["--proxy", "http://a b", "-x", "its", "a b", ""])
    }
    @Test func quotingSurvivesARoundTrip() {
        let arguments = ["-o", "/tmp/My Videos/%(title)s [x].%(ext)s", "it's"]
        #expect(CommandLineText.split(CommandLineText.join(arguments)) == arguments)
    }
    @Test func parsesTimes() {
        #expect(Format.seconds(from: "90") == 90)
        #expect(Format.seconds(from: "1:30.5") == 90.5)
        #expect(Format.seconds(from: "01:00:05") == 3605)
        #expect(Format.seconds(from: "") == nil)
        #expect(Format.seconds(from: "a:1") == nil)
    }
    @Test func clipRangeRoundTrips() {
        #expect(ClipRange.join("0:30", "") == "*0:30-inf")
        #expect(ClipRange.split("*0:30-inf") == ("0:30", ""))
        #expect(ClipRange.join("", "") == "")
    }
}

@Suite struct Persistence {
    @Test func oldSettingsSurviveNewProperties() throws {
        // A settings blob from 1.x that lacks newer keys and has one invalid value.
        let old = Data(#"{"quality":"p720","subLangs":"de","container":"avi","useArchive":true}"#.utf8)
        let merged = Storage.merged(old, over: DownloadOptions.default)
        #expect(merged.quality == .p720)
        #expect(merged.subLangs == "de")
        #expect(merged.useArchive)
        #expect(merged.container == .auto)
    }
    @Test func neverReusesAnExistingName() throws {
        let folder = try temporaryFolder()
        let first = folder.appending(path: "a.mp4")
        try Data().write(to: first)
        #expect(FileNames.unique(first).lastPathComponent == "a 2.mp4")
        #expect(FileNames.unique(first, reserved: [folder.appending(path: "a 2.mp4").path]).lastPathComponent == "a 3.mp4")
    }
}

func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "vd-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}
