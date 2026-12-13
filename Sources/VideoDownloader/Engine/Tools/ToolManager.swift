import Foundation
import Observation

/// Single source of truth for which engines are installed, which versions exist
/// upstream and what is currently being updated.
@Observable @MainActor
final class ToolManager {
    enum Activity: Equatable {
        case idle
        case checking
        case downloading(Double)
        case waitingForJobs
    }

    struct State {
        var installation: ToolInstallation?
        var latest: ToolRelease?
        var activity: Activity = .idle
        var error: String?
        var hasManagedCopy = false
        /// Another installation to return to if the downloaded copy is removed.
        var hasFallback = false
    }

    private(set) var states: [Tool: State] = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, State()) })
    private(set) var lastChecked: Date?
    private(set) var isReady = false

    var autoCheck: Bool {
        didSet { defaults.set(autoCheck, forKey: "Engines.autoCheck") }
    }
    var autoInstall: Bool {
        didSet {
            defaults.set(autoInstall, forKey: "Engines.autoInstall")
            needsAutoInstallChoice = false
        }
    }
    /// True until the user has decided about automatic installation (first launch).
    private(set) var needsAutoInstallChoice: Bool

    /// True while downloads or conversions are running; engines are swapped afterwards.
    @ObservationIgnored var isBusy: @MainActor () -> Bool = { false }

    @ObservationIgnored private let locator: ToolLocator
    @ObservationIgnored private let installer: ToolInstaller
    @ObservationIgnored private let source: any ReleaseSource
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    init(locator: ToolLocator = .standard, source: any ReleaseSource = OnlineReleaseSource(),
         defaults: UserDefaults = .standard) {
        self.locator = locator
        self.installer = ToolInstaller(locator: locator)
        self.source = source
        self.defaults = defaults
        self.autoCheck = defaults.object(forKey: "Engines.autoCheck") as? Bool ?? true
        self.autoInstall = defaults.bool(forKey: "Engines.autoInstall")
        self.needsAutoInstallChoice = defaults.object(forKey: "Engines.autoInstall") == nil
        // Usable immediately; versions are filled in by `refreshInstalled()`.
        for tool in Tool.allCases {
            let found = locator.installations(of: tool)
            states[tool]?.installation = found.first
            states[tool]?.hasManagedCopy = found.contains { $0.source == .updated }
            states[tool]?.hasFallback = found.contains { $0.source != .updated }
        }
    }

    subscript(tool: Tool) -> State { states[tool] ?? State() }

    var paths: ToolPaths {
        let ffmpeg = self[.ffmpeg].installation
        return ToolPaths(ytdlp: self[.ytdlp].installation?.executables["yt-dlp_macos"],
                         ffmpeg: ffmpeg?.executables["ffmpeg"],
                         ffprobe: ffmpeg?.executables["ffprobe"],
                         deno: self[.deno].installation?.executables["deno"])
    }

    /// Waits for the first version scan, so jobs start with the right binaries.
    func readyPaths() async -> ToolPaths {
        if !isReady { await refreshInstalled() }
        return paths
    }

    var missing: [Tool] { Tool.allCases.filter { self[$0].installation == nil } }

    func hasUpdate(_ tool: Tool) -> Bool {
        guard let latest = self[tool].latest else { return false }
        guard let installation = self[tool].installation else { return true }
        guard let current = installation.version else { return false }
        return Version.isNewer(latest.version, than: current)
    }

    var updatable: [Tool] { Tool.allCases.filter(hasUpdate) }
    var isWorking: Bool { Tool.allCases.contains { self[$0].activity != .idle } }

    // One plain task per engine, each writing only its own state. A task group that
    // returns `(Tool, …)` tuples is miscompiled in optimised builds (Swift 6.4):
    // every result arrives labelled with the same engine.

    func refreshInstalled() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task {
            await forEach(Tool.allCases) { tool in
                let scan = await Self.scan(tool, locator: self.locator)
                self.states[tool]?.installation = scan.installation
                self.states[tool]?.hasManagedCopy = scan.hasManagedCopy
                self.states[tool]?.hasFallback = scan.hasFallback
            }
            isReady = true
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private nonisolated static func scan(
        _ tool: Tool, locator: ToolLocator
    ) async -> (installation: ToolInstallation?, hasManagedCopy: Bool, hasFallback: Bool) {
        var found = locator.installations(of: tool)
        for index in found.indices {
            guard let url = found[index].executables[tool.executables[0]],
                  let result = try? await ProcessRunner.capture(url, tool.versionArguments) else { continue }
            found[index].version = tool.parseVersion(result.stdout)
        }
        return (ToolLocator.choose(tool, from: found), found.contains { $0.source == .updated },
                found.contains { $0.source != .updated })
    }

    func checkForUpdates() async {
        // Marked first: reading the installed versions can take seconds too.
        let tools = Tool.allCases.filter { self[$0].activity == .idle }
        for tool in tools {
            states[tool]?.activity = .checking
            states[tool]?.error = nil
        }
        await refreshInstalled()
        await forEach(tools) { tool in
            do {
                self.states[tool]?.latest = try await self.source.latest(of: tool)
            } catch {
                self.states[tool]?.error = error.localizedDescription
            }
            self.states[tool]?.activity = .idle
        }
        lastChecked = .now
        if autoInstall { await installAll() }
    }

    /// The answer to the first-launch question. "Yes" installs right away.
    func chooseAutoInstall(_ enabled: Bool) async {
        autoInstall = enabled
        guard enabled else { return }
        autoCheck = true   // nothing gets installed without looking for it
        // A check that is still running installs on its own when it finishes.
        guard !Tool.allCases.contains(where: { self[$0].activity == .checking }) else { return }
        if lastChecked == nil { await checkForUpdates() } else { await installAll() }
    }

    func installAll() async {
        await forEach(updatable) { await self.install($0) }
    }

    /// Runs the work for all engines concurrently and waits for all of them.
    private func forEach(_ tools: [Tool], _ work: @escaping @MainActor (Tool) async -> Void) async {
        let tasks = tools.map { tool in Task { await work(tool) } }
        for task in tasks { await task.value }
    }

    func install(_ tool: Tool) async {
        guard self[tool].activity == .idle else { return }
        states[tool]?.error = nil
        states[tool]?.activity = .downloading(0)
        do {
            var release = self[tool].latest
            if release == nil { release = try await source.latest(of: tool) }
            guard let release else { return }
            states[tool]?.latest = release

            let staged = try await installer.stage(tool, release: release) { fraction in
                Task { @MainActor in self.showProgress(fraction, for: tool) }
            }
            while isBusy() {
                states[tool]?.activity = .waitingForJobs
                try await Task.sleep(for: .seconds(1))
            }
            try installer.activate(staged)
        } catch {
            states[tool]?.error = error.localizedDescription
        }
        states[tool]?.activity = .idle
        await refreshInstalled()
    }

    private func showProgress(_ fraction: Double, for tool: Tool) {
        // Updates arrive out of order; the bar only moves forward.
        if case .downloading(let old) = self[tool].activity, fraction > old {
            states[tool]?.activity = .downloading(fraction)
        }
    }

    func revert(_ tool: Tool) async {
        guard self[tool].activity == .idle, self[tool].hasFallback, !isBusy() else { return }
        do { try installer.removeManaged(tool) }
        catch { states[tool]?.error = error.localizedDescription }
        await refreshInstalled()
    }
}
