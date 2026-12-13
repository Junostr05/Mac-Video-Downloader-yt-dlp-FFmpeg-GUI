import SwiftUI

@main
struct VideoDownloaderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Video Downloader", id: "main") {
            MainView()
                .environment(delegate.model)
        }
        .defaultSize(width: 1100, height: 700)
        .commands { AppCommands(model: delegate.model) }

        Settings {
            SettingsView()
                .environment(delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private let indicator = ActivityIndicator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        indicator.observe(model)
        Task { await model.start() }
    }

    /// Videos dropped on the Dock icon or opened with "Open With".
    func application(_ application: NSApplication, open urls: [URL]) {
        model.openInConverter(urls.filter(\.isFileURL))
    }

    /// Downloads continue with the window closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.activeCount > 0 {
            let alert = NSAlert()
            alert.messageText = String(localized: "Quit while work is in progress?")
            alert.informativeText = String(localized: "Running downloads and conversions will stop. Downloads can be continued later.")
            alert.addButton(withTitle: String(localized: "Quit"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        }
        model.shutdown()
        return .terminateNow
    }
}
