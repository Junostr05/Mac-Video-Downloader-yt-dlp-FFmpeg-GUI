import SwiftUI

/// Output folder as a native pop-up with the usual places.
struct FolderPicker: View {
    var title: LocalizedStringKey
    @Binding var path: String

    var body: some View {
        LabeledContent(title) {
            Menu {
                ForEach(shortcuts, id: \.self) { url in
                    Button(name(url)) { path = url.path }
                }
                Divider()
                Button("Choose…", action: choose)
                Button("Show in Finder") { NSWorkspace.shared.open(current) }
            } label: {
                Label(name(current), systemImage: "folder")
            }
            .help(current.path)
        }
    }

    private var current: URL { URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory) }
    private var shortcuts: [URL] { [.downloadsDirectory, .moviesDirectory, .desktopDirectory] }

    private func name(_ url: URL) -> String {
        FileManager.default.displayName(atPath: url.path)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = current
        if panel.runModal() == .OK, let url = panel.url { path = url.path }
    }
}
