import SwiftUI

struct AppCommands: Commands {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Download") {
                openWindow(id: "main")
                model.focusLinkField()
            }
            .keyboardShortcut("n")
            Button("Paste Link and Download") {
                openWindow(id: "main")
                model.pasteAndDownload()
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
            Divider()
            Button("Add Files to Convert…") {
                openWindow(id: "main")
                model.chooseFilesToConvert()
            }
            .keyboardShortcut("o")
        }

        CommandGroup(after: .appInfo) {
            Button("Check for App Updates…") {
                openWindow(id: "main")
                Task { await model.checkForAppUpdate() }
            }
            Button("What’s New") {
                openWindow(id: "main")
                model.showWhatsNew()
            }
            Button("Check for Engine Updates…") {
                model.settingsTab = .engines
                openSettings()
                Task { await model.tools.checkForUpdates() }
            }
        }

        CommandGroup(before: .sidebar) {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.label) {
                    openWindow(id: "main")
                    model.selection = item
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
        }

        CommandMenu("Transfers") {
            Button(model.downloads.isPaused ? "Resume All Downloads" : "Pause All Downloads") {
                model.downloads.isPaused ? model.downloads.resume() : model.downloads.pause()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(!model.downloads.hasWork && !model.downloads.isPaused)
            Button("Cancel All Downloads") { model.downloads.cancelAll() }
                .disabled(!model.downloads.hasWork)
            Divider()
            Button(model.convert.isPaused ? "Resume Conversions" : "Pause Conversions") {
                model.convert.isPaused ? model.convert.resume() : model.convert.pause()
            }
            .disabled(!model.convert.hasWork && !model.convert.isPaused)
            Button("Cancel All Conversions") { model.convert.cancelAll() }
                .disabled(!model.convert.hasWork)
            Divider()
            Button("Clear Finished") {
                model.downloads.clearFinished()
                model.convert.clearFinished()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
        }

        SidebarCommands()
        CommandGroup(after: .sidebar) {
            Button(model.showInspector ? "Hide Options" : "Show Options") { model.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
    }
}
