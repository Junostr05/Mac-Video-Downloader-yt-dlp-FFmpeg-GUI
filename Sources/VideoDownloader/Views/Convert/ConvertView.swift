import QuickLook
import SwiftUI

struct ConvertView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Set<UUID> = []
    @State private var quickLook: URL?
    @State private var logContent: LogContent?

    var body: some View {
        let queue = model.convert
        List(selection: $selected) {
            if !queue.staged.isEmpty {
                Section("Ready to Convert") {
                    ForEach(queue.staged) { file in
                        StagedFileRow(file: file).tag(file.id)
                    }
                }
            }
            if !queue.jobs.isEmpty {
                Section("Conversions") {
                    ForEach(queue.jobs) { job in
                        ConvertRow(job: job, showLog: { showLog(job) }).tag(job.id)
                    }
                }
            }
        }
        .listStyle(.inset)
        .overlay {
            if queue.staged.isEmpty && queue.jobs.isEmpty {
                ContentUnavailableView {
                    Label("Drop Files to Convert", systemImage: "square.and.arrow.down.on.square")
                } description: {
                    Text("Videos, audio, images or whole folders. Your originals are never changed.")
                } actions: {
                    Button("Add Files…") { model.chooseFilesToConvert() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            menu(for: ids)
        } primaryAction: { ids in
            urls(for: ids).forEach { _ = NSWorkspace.shared.open($0) }
        }
        .onDeleteCommand { remove(selected) }
        .onKeyPress(.space) {
            guard let file = urls(for: selected).first else { return .ignored }
            quickLook = quickLook == nil ? file : nil
            return .handled
        }
        .quickLookPreview($quickLook)
        .navigationTitle("Convert")
        .navigationSubtitle(queue.isPaused ? String(localized: "Paused") : "")
        .toolbar {
            ToolbarItemGroup {
                Button("Add Files", systemImage: "plus") { model.chooseFilesToConvert() }
                    .help("Add files or folders (⌘O)")
                Button(queue.isPaused ? "Resume" : "Pause",
                       systemImage: queue.isPaused ? "play.fill" : "pause.fill") {
                    queue.isPaused ? queue.resume() : queue.pause()
                }
                .disabled(!queue.hasWork && !queue.isPaused)
                .help("A paused conversion starts over when resumed.")
                Button("Clear Finished", systemImage: "clear") { queue.clearFinished() }
                    .disabled(!queue.jobs.contains { $0.state.isFinished })
                    .help("Remove finished entries from the list. Files stay on disk.")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button("Options", systemImage: "sidebar.trailing") { model.showInspector.toggle() }
                    .help("Show or hide conversion options")
            }
        }
        .sheet(item: $logContent) { LogSheet(content: $0) }
    }

    /// The files behind the selected rows: inputs while waiting, outputs when done.
    private func urls(for ids: Set<UUID>) -> [URL] {
        model.convert.staged.filter { ids.contains($0.id) }.map(\.url)
            + model.convert.jobs.filter { ids.contains($0.id) }.map { $0.outputURL ?? $0.input }
    }

    @ViewBuilder private func menu(for ids: Set<UUID>) -> some View {
        let files = urls(for: ids)
        let jobs = model.convert.jobs.filter { ids.contains($0.id) }
        if !files.isEmpty {
            Button("Open") { files.forEach { _ = NSWorkspace.shared.open($0) } }
            Button("Quick Look") { quickLook = files.first }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(files) }
            if let job = jobs.first, jobs.count == 1 {
                Button("Show Log…") { showLog(job) }
            }
            Divider()
            if jobs.contains(where: { !$0.state.isFinished }) {
                Button("Cancel Conversion") { jobs.forEach(model.convert.cancel) }
            }
            if jobs.contains(where: { $0.state.isFinished }) {
                Button("Convert Again") { jobs.forEach(model.convert.retry) }
            }
            Button("Remove from List", role: .destructive) { remove(ids) }
        }
    }

    private func remove(_ ids: Set<UUID>) {
        model.convert.unstage(ids)
        model.convert.remove(ids)
        selected.subtract(ids)
    }

    private func showLog(_ job: ConvertJob) {
        logContent = LogContent(title: job.input.lastPathComponent, lines: { job.log },
                                command: FFmpegArguments.command(input: job.input, options: job.options))
    }
}
