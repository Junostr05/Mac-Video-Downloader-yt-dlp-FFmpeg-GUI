import QuickLook
import SwiftUI

struct DownloadsView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Set<UUID> = []
    @State private var search = ""
    @State private var quickLook: URL?
    @State private var logContent: LogContent?

    private var visible: [DownloadJob] {
        model.downloads.jobs.filter { job in
            model.selection.includes(job)
                && (search.isEmpty || job.title.localizedStandardContains(search)
                    || job.url.localizedStandardContains(search))
        }
    }

    var body: some View {
        let jobs = visible
        List(selection: $selected) {
            ForEach(jobs) { job in
                DownloadRow(job: job, showLog: { showLog(job) })
                    .tag(job.id)
            }
        }
        .listStyle(.inset)
        .overlay { if jobs.isEmpty { emptyState } }
        .topBar {
            VStack(spacing: 10) {
                LinkBar()
                PreviewCard()
                AppUpdateBanner()
                EngineBanner()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            menu(for: ids)
        } primaryAction: { ids in
            open(ids)
        }
        .onDeleteCommand { remove(selected) }
        .onKeyPress(.space) {
            guard let file = selectedJobs(selected).compactMap(\.existingFile).first else { return .ignored }
            quickLook = quickLook == nil ? file : nil
            return .handled
        }
        .onPasteCommand(of: [.plainText, .url]) { providers in paste(providers) }
        .quickLookPreview($quickLook)
        .searchable(text: $search, prompt: "Search Downloads")
        .navigationTitle(model.selection.label)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .sheet(item: $logContent) { LogSheet(content: $0) }
    }

    private var subtitle: String {
        let downloads = model.downloads
        if downloads.isPaused { return String(localized: "Paused") }
        if downloads.activeCount > 0 {
            return String(localized: "\(downloads.activeCount) running, \(downloads.queuedCount) waiting")
        }
        return ""
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        let downloads = model.downloads
        ToolbarItemGroup {
            Button(downloads.isPaused ? "Resume All" : "Pause All",
                   systemImage: downloads.isPaused ? "play.fill" : "pause.fill") {
                downloads.isPaused ? downloads.resume() : downloads.pause()
            }
            .disabled(!downloads.hasWork && !downloads.isPaused)
            .help(downloads.isPaused ? "Resume all downloads" : "Pause all downloads")
            Button("Clear Finished", systemImage: "clear") { downloads.clearFinished() }
                .disabled(!downloads.jobs.contains { $0.state.isFinished })
                .help("Remove finished entries from the list. Files stay on disk.")
        }
        if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
        ToolbarItem {
            Button("Options", systemImage: "sidebar.trailing") { model.showInspector.toggle() }
                .help("Show or hide download options")
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else {
            switch model.selection {
            case .all:
                ContentUnavailableView {
                    Label("No Downloads Yet", systemImage: "arrow.down.circle")
                } description: {
                    Text("Paste a link into the field above, press ⌘V, or drag a link from your browser into this window.")
                }
            case .active:
                ContentUnavailableView("Nothing in Progress", systemImage: "arrow.triangle.2.circlepath")
            case .completed:
                ContentUnavailableView("No Completed Downloads", systemImage: "checkmark.circle")
            case .failed, .convert:
                ContentUnavailableView("No Failed Downloads", systemImage: "checkmark.seal")
            }
        }
    }

    private func selectedJobs(_ ids: Set<UUID>) -> [DownloadJob] {
        model.downloads.jobs.filter { ids.contains($0.id) }
    }

    @ViewBuilder private func menu(for ids: Set<UUID>) -> some View {
        let jobs = selectedJobs(ids)
        let files = jobs.compactMap(\.existingFile)
        if !jobs.isEmpty {
            if !files.isEmpty {
                Button("Open") { files.forEach { _ = NSWorkspace.shared.open($0) } }
                Button("Quick Look") { quickLook = files.first }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
                Button("Convert…") { model.openInConverter(files) }
                Divider()
            }
            Button(jobs.count == 1 ? "Copy Link" : "Copy Links") {
                Pasteboard.copy(jobs.map(\.url).joined(separator: "\n"))
            }
            Button("Open Page in Browser") {
                jobs.compactMap { URL(string: $0.url) }.forEach { _ = NSWorkspace.shared.open($0) }
            }
            if let job = jobs.first, jobs.count == 1 {
                Button("Show Log…") { showLog(job) }
            }
            Divider()
            if jobs.contains(where: { !$0.state.isFinished }) {
                Button("Cancel Download") { jobs.forEach(model.downloads.cancel) }
            }
            if jobs.contains(where: { $0.state.isFinished }) {
                Button("Download Again") { jobs.forEach(model.downloads.retry) }
            }
            Button("Remove from List", role: .destructive) { remove(ids) }
            if !files.isEmpty {
                Button("Move File to Trash", role: .destructive) { trash(jobs) }
            }
        }
    }

    private func open(_ ids: Set<UUID>) {
        for job in selectedJobs(ids) {
            if let file = job.existingFile { NSWorkspace.shared.open(file) } else { showLog(job) }
        }
    }

    private func remove(_ ids: Set<UUID>) {
        model.downloads.remove(ids)
        selected.subtract(ids)
    }

    private func trash(_ jobs: [DownloadJob]) {
        let targets = jobs.compactMap { job in job.existingFile.map { (path: $0.path, id: job.id) } }
        NSWorkspace.shared.recycle(targets.map { URL(filePath: $0.path) }) { moved, _ in
            let gone = Set(moved.keys.map(\.path))
            Task { @MainActor in remove(Set(targets.filter { gone.contains($0.path) }.map(\.id))) }
        }
    }

    private func showLog(_ job: DownloadJob) {
        logContent = LogContent(
            title: job.title,
            lines: { job.log },
            command: YTDLPArguments.command(url: job.url, options: job.options, tools: model.tools.paths))
    }

    private func paste(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: String.self) { text, _ in
                guard let text else { return }
                Task { @MainActor in model.offer(text) }
            }
        }
    }
}
