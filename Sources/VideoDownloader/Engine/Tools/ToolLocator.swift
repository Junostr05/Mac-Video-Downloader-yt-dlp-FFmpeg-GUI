import Foundation

/// Finds installations of each tool: app-managed updates, the app bundle, the
/// development `Vendor/bin` folder and Homebrew.
struct ToolLocator: Sendable {
    var managedRoot: URL
    var bundledFolders: [URL]
    var systemFolders: [URL]

    static let standard: ToolLocator = {
        var bundled: [URL] = []
        if let resources = Bundle.main.resourceURL { bundled.append(resources.appending(path: "bin")) }
        // `swift run` / tests: walk up from the working directory to find Vendor/bin.
        var folder = URL(filePath: FileManager.default.currentDirectoryPath)
        for _ in 0..<4 {
            bundled.append(folder.appending(path: "Vendor/bin"))
            folder.deleteLastPathComponent()
        }
        return ToolLocator(
            managedRoot: Storage.supportDirectory.appending(path: "Engines", directoryHint: .isDirectory),
            bundledFolders: bundled,
            systemFolders: [URL(filePath: "/opt/homebrew/bin"), URL(filePath: "/usr/local/bin")])
    }()

    func managedFolder(_ tool: Tool) -> URL {
        managedRoot.appending(path: tool.rawValue, directoryHint: .isDirectory)
    }

    /// All complete installations, most preferred source first.
    func installations(of tool: Tool) -> [ToolInstallation] {
        var found: [ToolInstallation] = []
        if let managed = installation(tool, names: tool.executables, in: managedFolder(tool), source: .updated) {
            found.append(managed)
        }
        if let bundled = bundledFolders.lazy.compactMap({
            installation(tool, names: tool.executables, in: $0, source: .bundled)
        }).first {
            found.append(bundled)
        }
        if let system = systemFolders.lazy.compactMap({
            installation(tool, names: tool.systemNames, in: $0, source: .system)
        }).first {
            found.append(system)
        }
        return found
    }

    private func installation(_ tool: Tool, names: [String], in folder: URL,
                              source: ToolSource) -> ToolInstallation? {
        var executables: [String: URL] = [:]
        for (canonical, name) in zip(tool.executables, names) {
            let url = folder.appending(path: name)
            guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
            executables[canonical] = url
        }
        return ToolInstallation(source: source, executables: executables)
    }

    /// Picks the installation to use. For FFmpeg the app's own builds win over the
    /// system one (Homebrew's build omits filters such as `subtitles`); for the
    /// others the newest version wins.
    static func choose(_ tool: Tool, from candidates: [ToolInstallation]) -> ToolInstallation? {
        var pool = candidates
        if tool == .ffmpeg {
            let own = candidates.filter { $0.source != .system }
            if !own.isEmpty { pool = own }
        }
        return pool.reduce(nil) { best, candidate in
            guard let best else { return candidate }
            guard let new = candidate.version else { return best }
            guard let old = best.version else { return candidate }
            return Version.isNewer(new, than: old) ? candidate : best
        }
    }
}
