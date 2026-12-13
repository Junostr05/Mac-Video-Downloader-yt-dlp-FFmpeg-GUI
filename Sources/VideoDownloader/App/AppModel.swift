import AppKit
import Observation
import SwiftUI

enum SidebarItem: String, Hashable, CaseIterable, Identifiable {
    case all, active, completed, failed, convert
    var id: Self { self }

    var label: String {
        switch self {
        case .all:       String(localized: "All Downloads")
        case .active:    String(localized: "In Progress")
        case .completed: String(localized: "Completed")
        case .failed:    String(localized: "Failed")
        case .convert:   String(localized: "Convert")
        }
    }

    var symbol: String {
        switch self {
        case .all:       "arrow.down.circle"
        case .active:    "arrow.triangle.2.circlepath"
        case .completed: "checkmark.circle"
        case .failed:    "exclamationmark.triangle"
        case .convert:   "wand.and.stars"
        }
    }

    @MainActor func includes(_ job: DownloadJob) -> Bool {
        switch self {
        case .all, .convert: true
        case .active:        !job.state.isFinished
        case .completed:     job.state == .completed || { if case .skipped = job.state { true } else { false } }()
        case .failed:        job.state.isFailure || job.state == .cancelled
        }
    }
}

enum SettingsTab: Hashable { case general, engines }

enum PreviewState: Equatable {
    case idle
    case loading(String)
    case loaded(String, MediaPreview)
    case failed(String, String)
}

struct PendingPlaylist: Identifiable {
    let id = UUID()
    var title: String
    var entries: [MediaPreview.Entry]
    var options: DownloadOptions
}

@Observable @MainActor
final class AppModel {
    let tools: ToolManager
    let downloads: DownloadQueue
    let convert: ConvertQueue
    let appUpdate: AppUpdate
    var whatsNew: [ReleaseNotes]
    var showingWhatsNew: Bool

    var selection: SidebarItem = .all
    var settingsTab: SettingsTab = .general
    var showInspector: Bool {
        didSet { defaults.set(showInspector, forKey: "UI.inspector") }
    }
    var options: DownloadOptions {
        didSet { Storage.save(options, key: "DownloadOptions.v1", to: defaults) }
    }
    var convertOptions: ConvertOptions {
        didSet { Storage.save(convertOptions, key: "ConvertOptions.v1", to: defaults) }
    }
    private(set) var customPresets: [ConvertPreset] = []

    var linkText = "" {
        didSet { if linkText != oldValue { linkChanged() } }
    }
    private(set) var preview: PreviewState = .idle
    private(set) var expandingPlaylists = 0
    var pendingPlaylist: PendingPlaylist?
    var message: String?
    private(set) var linkFocusRequest = 0
    var updateBannerDismissed = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored let notifier = Notifier()

    init(tools: ToolManager? = nil, defaults: UserDefaults = .standard,
         historyURL: URL? = Storage.supportDirectory.appending(path: "history.json")) {
        let tools = tools ?? ToolManager(defaults: defaults)
        self.tools = tools
        self.defaults = defaults
        downloads = DownloadQueue(tools: tools, historyURL: historyURL, defaults: defaults)
        convert = ConvertQueue(tools: tools, defaults: defaults)
        appUpdate = AppUpdate(defaults: defaults)
        let updated = appUpdate.currentVersion.map { ReleaseNotes.afterUpdate(to: $0, defaults: defaults) } ?? []
        whatsNew = updated
        showingWhatsNew = !updated.isEmpty
        showInspector = defaults.object(forKey: "UI.inspector") as? Bool ?? true
        options = Storage.load("DownloadOptions.v1", default: .default, from: defaults)
        convertOptions = Storage.load("ConvertOptions.v1", default: .default, from: defaults)
        customPresets = Self.loadPresets(from: defaults)

        tools.isBusy = { [downloads, convert] in downloads.activeCount + convert.activeCount > 0 }
        downloads.onJobEnded = { [weak self] job in self?.downloadEnded(job) }
        convert.onJobEnded = { [weak self] job in self?.conversionEnded(job) }
    }

    func start() async {
        if appUpdate.checkAtLaunch { Task { await appUpdate.check() } }
        await tools.refreshInstalled()
        if tools.autoCheck { await tools.checkForUpdates() }
    }

    func showWhatsNew() {
        whatsNew = ReleaseNotes.all
        showingWhatsNew = true
    }

    func installAppUpdate() async {
        guard await appUpdate.install(isBusy: { activeCount > 0 }) else { return }
        do {
            try AppInstaller.reopenAfterExit(Bundle.main.bundleURL, process: ProcessInfo.processInfo.processIdentifier)
            NSApp.terminate(nil)
        } catch {
            message = String(localized: "The update is installed. Quit and open the app again.")
        }
    }

    func checkForAppUpdate() async {
        switch await appUpdate.check() {
        case .newer:
            appUpdate.dismissed = false
            if selection == .convert { selection = .all }
        case .upToDate:
            message = String(localized: "You have the latest version (\(appUpdate.currentVersion ?? "–")).")
        case .failed(let reason):
            message = String(localized: "Could not check for app updates: \(reason)")
        }
    }

    var links: [String] { Self.links(in: linkText) }

    static func links(in text: String) -> [String] {
        let found = LinkExtractor.links(in: text)
        if !found.isEmpty { return found }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.prefixMatch(of: /(yt|sc)search\d*:/) != nil ? [trimmed] : []
    }

    func focusLinkField() {
        if selection == .convert { selection = .all }
        linkFocusRequest += 1
    }

    func offer(_ text: String) {
        let found = Self.links(in: text)
        guard !found.isEmpty else {
            message = String(localized: "There is no link in the pasted text.")
            return
        }
        if selection == .convert { selection = .all }
        linkText = found.joined(separator: "\n")
    }

    func pasteAndDownload() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        offer(text)
        submit()
    }

    func submit() {
        let links = links
        guard !links.isEmpty else {
            if !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                message = String(localized: "This doesn’t look like a link.")
            }
            return
        }
        let options = options
        var batch: [(url: String, title: String?)] = []
        for link in links {
            if case .loaded(link, let media) = preview {
                if media.isPlaylist {
                    addPlaylist(media.title, media.entries, options: options)
                } else {
                    batch.append((link, media.title))
                }
            } else if MediaProbe.looksLikePlaylist(link) {
                expand(link, options: options)
            } else {
                batch.append((link, nil))
            }
        }
        if downloads.add(batch, options: options).count < batch.count {
            message = String(localized: "Already in the queue with the same settings.")
        }
        linkText = ""
        if selection != .all && selection != .active { selection = .all }
        notifier.requestPermission()
    }

    func add(_ playlist: PendingPlaylist) {
        downloads.add(playlist.entries.map { ($0.url, $0.title) }, options: playlist.options)
    }

    private func addPlaylist(_ title: String, _ entries: [MediaPreview.Entry], options: DownloadOptions) {
        let playlist = PendingPlaylist(title: title, entries: entries, options: options)
        if entries.count > 25 { pendingPlaylist = playlist } else { add(playlist) }
    }

    private func expand(_ link: String, options: DownloadOptions) {
        expandingPlaylists += 1
        Task {
            defer { expandingPlaylists -= 1 }
            let paths = await tools.readyPaths()
            if let media = try? await MediaProbe.probe(url: link, options: options, tools: paths), media.isPlaylist {
                addPlaylist(media.title, media.entries, options: options)
            } else {
                downloads.add(url: link, options: options)
            }
        }
    }

    private func linkChanged() {
        probeTask?.cancel()
        let links = links
        guard links.count == 1, let link = links.first, link.hasPrefix("http") else {
            preview = .idle
            return
        }
        if case .loaded(link, _) = preview { return }
        preview = .loading(link)
        probeTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let paths = await tools.readyPaths()
            do {
                let media = try await MediaProbe.probe(url: link, options: options, tools: paths)
                guard !Task.isCancelled else { return }
                preview = .loaded(link, media)
            } catch {
                guard !Task.isCancelled else { return }
                preview = .failed(link, error.localizedDescription)
            }
        }
    }

    func chooseFilesToConvert() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose videos, audio, images or whole folders.")
        if panel.runModal() == .OK { openInConverter(panel.urls) }
    }

    func openInConverter(_ urls: [URL]) {
        convert.stage(urls)
        selection = .convert
    }

    var presets: [ConvertPreset] { ConvertPreset.builtIns() + customPresets }

    func apply(_ preset: ConvertPreset) {
        var options = preset.options
        options.outputDir = convertOptions.outputDir
        convertOptions = options
    }

    func savePreset(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let preset = ConvertPreset(name: name, options: convertOptions)
        if let index = customPresets.firstIndex(where: { $0.name == name }) {
            customPresets[index] = preset
        } else {
            customPresets.append(preset)
        }
        Storage.save(customPresets, key: "ConvertPresets.v1", to: defaults)
    }

    func deletePreset(_ preset: ConvertPreset) {
        customPresets.removeAll { $0.id == preset.id }
        Storage.save(customPresets, key: "ConvertPresets.v1", to: defaults)
    }

    private static func loadPresets(from defaults: UserDefaults) -> [ConvertPreset] {
        guard let data = defaults.data(forKey: "ConvertPresets.v1"),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let name = item["name"] as? String, let options = item["options"],
                  let optionData = try? JSONSerialization.data(withJSONObject: options) else { return nil }
            let id = (item["id"] as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
            return ConvertPreset(id: id, name: name,
                                 options: Storage.merged(optionData, over: ConvertOptions.default))
        }
    }

    var activeCount: Int { downloads.activeCount + convert.activeCount }

    func shutdown() {
        downloads.shutdown()
        convert.shutdown()
    }

    private func downloadEnded(_ job: DownloadJob) {
        switch job.state {
        case .completed:
            notifier.post(title: String(localized: "Download complete"), body: job.title)
        case .failed:
            notifier.post(title: String(localized: "Download failed"), body: job.title)
        default:
            break
        }
    }

    private func conversionEnded(_ job: ConvertJob) {
        if job.state == .completed && !convert.hasWork {
            notifier.post(title: String(localized: "Conversion complete"), body: job.input.lastPathComponent)
        }
    }
}
