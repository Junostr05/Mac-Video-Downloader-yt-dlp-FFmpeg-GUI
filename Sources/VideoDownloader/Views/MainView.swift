import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            Group {
                if model.selection == .convert { ConvertView() } else { DownloadsView() }
            }
            .inspector(isPresented: $model.showInspector) {
                Group {
                    if model.selection == .convert { ConvertInspector() } else { DownloadInspector() }
                }
                .inspectorColumnWidth(min: 270, ideal: 300, max: 420)
            }
        }
        .frame(minWidth: 1000, minHeight: 560)
        .sheet(isPresented: Binding(get: { model.tools.needsAutoInstallChoice }, set: { _ in })) {
            AutoUpdateQuestion()
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $model.showingWhatsNew) {
            WhatsNewSheet(notes: model.whatsNew)
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            if !files.isEmpty { model.openInConverter(files) }
            let web = urls.filter { !$0.isFileURL }.map(\.absoluteString)
            if !web.isEmpty { model.offer(web.joined(separator: "\n")) }
            return !urls.isEmpty
        }
        .alert(model.message ?? "", isPresented: Binding(
            get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(
            "Download \(model.pendingPlaylist?.entries.count ?? 0) videos?",
            isPresented: Binding(get: { model.pendingPlaylist != nil },
                                 set: { if !$0 { model.pendingPlaylist = nil } }),
            presenting: model.pendingPlaylist
        ) { playlist in
            Button("Download All") { model.add(playlist) }
            Button("Cancel", role: .cancel) {}
        } message: { playlist in
            Text("From the playlist “\(playlist.title)”.")
        }
    }
}
