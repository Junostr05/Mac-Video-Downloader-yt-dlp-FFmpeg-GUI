import Foundation
import Testing
@testable import VideoDownloader

@MainActor @Suite struct AppUpdates {
    private let base = "https://github.com/x/y/releases"

    private func update(running: String?, leadsTo path: String) -> AppUpdate {
        let page = URL(string: base + path)!
        return AppUpdate(currentVersion: running, defaults: UserDefaults(suiteName: "vd-\(UUID().uuidString)")!,
                         lookUp: { page })
    }

    @Test func announcesOnlyNewerReleases() async {
        let older = update(running: "2.0.9", leadsTo: "/tag/v2.0.24")
        #expect(await older.check() == .newer(.init(version: "2.0.24", page: URL(string: base + "/tag/v2.0.24")!)))
        #expect(older.available?.version == "2.0.24")

        for running in ["2.0.24", "2.0.30", "3.0"] {
            let current = update(running: running, leadsTo: "/tag/v2.0.24")
            #expect(await current.check() == .upToDate, "\(running)")
            #expect(current.available == nil)
        }
    }

    @Test func staysQuietWithoutReleaseOrBundle() async {
        #expect(await update(running: "1.0", leadsTo: "").check() == .upToDate)
        #expect(await update(running: nil, leadsTo: "/tag/v9.9").check() == .upToDate)
    }

    @Test func reportsFailuresAndRemembersTheSwitch() async {
        let defaults = UserDefaults(suiteName: "vd-\(UUID().uuidString)")!
        let offline = AppUpdate(currentVersion: "1.0", defaults: defaults,
                                lookUp: { throw ToolError.failed("offline") })
        #expect(await offline.check() == .failed("offline"))
        #expect(offline.checkAtLaunch)
        offline.checkAtLaunch = false
        #expect(!AppUpdate(currentVersion: "1.0", defaults: defaults).checkAtLaunch)
    }
}
