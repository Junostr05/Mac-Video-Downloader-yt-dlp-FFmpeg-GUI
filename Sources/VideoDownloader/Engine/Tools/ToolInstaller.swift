import CryptoKit
import Foundation
import Synchronization

/// Downloads a release into a staging folder, verifies it and only then swaps it
/// into place. A failed or tampered download never touches the working copy.
struct ToolInstaller: Sendable {
    var locator: ToolLocator

    /// A downloaded and verified release waiting to be activated.
    struct Staged: Sendable {
        var tool: Tool
        var folder: URL
        var version: String
    }

    func stage(_ tool: Tool, release: ToolRelease,
               progress: @escaping @Sendable (Double) -> Void) async throws -> Staged {
        let files = FileManager.default
        try files.createDirectory(at: locator.managedRoot, withIntermediateDirectories: true)
        // Same volume as the destination, so the final move is atomic.
        let folder = locator.managedRoot.appending(path: ".staging-\(tool.rawValue)-\(UUID().uuidString)",
                                                   directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)

        do {
            for (index, asset) in release.assets.enumerated() {
                let download = folder.appending(path: "download-\(index)")
                try await Self.download(asset.url, to: download) { fraction in
                    progress((Double(index) + fraction) / Double(release.assets.count))
                }
                try await verify(download, against: asset, scratch: folder)

                let target = folder.appending(path: asset.executable)
                if asset.isZip {
                    let unpacked = folder.appending(path: "unpacked-\(index)", directoryHint: .isDirectory)
                    let result = try await ProcessRunner.capture(
                        URL(filePath: "/usr/bin/ditto"), ["-x", "-k", download.path, unpacked.path])
                    guard result.status == 0 else {
                        throw ToolError.failed(String(localized: "The downloaded archive is damaged."))
                    }
                    try files.moveItem(at: unpacked.appending(path: asset.executable), to: target)
                    try files.removeItem(at: unpacked)
                    try files.removeItem(at: download)
                } else {
                    try files.moveItem(at: download, to: target)
                }
                try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
                removexattr(target.path, "com.apple.quarantine", 0)
            }

            // The new binary must run here and report the promised version.
            let primary = folder.appending(path: tool.executables[0])
            let check = try await ProcessRunner.capture(primary, tool.versionArguments)
            guard check.status == 0, let version = tool.parseVersion(check.stdout),
                  !Version.isNewer(release.version, than: version),
                  !Version.isNewer(version, than: release.version) else {
                throw ToolError.failed(String(localized: "The downloaded \(tool.name) does not run correctly. The previous version stays active."))
            }
            return Staged(tool: tool, folder: folder, version: version)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    func activate(_ staged: Staged) throws {
        let destination = locator.managedFolder(staged.tool)
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged.folder)
        } else {
            try FileManager.default.moveItem(at: staged.folder, to: destination)
        }
    }

    /// Removes the app-managed copy, falling back to the bundled or system one.
    func removeManaged(_ tool: Tool) throws {
        let folder = locator.managedFolder(tool)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private func verify(_ file: URL, against asset: ReleaseAsset, scratch: URL) async throws {
        let list = scratch.appending(path: "checksums")
        try? FileManager.default.removeItem(at: list)
        try await Self.download(asset.checksumURL, to: list) { _ in }
        let text = try String(contentsOf: list, encoding: .utf8)
        try FileManager.default.removeItem(at: list)

        guard let expected = Self.checksum(for: asset.checksumName, in: text) else {
            throw ToolError.failed(String(localized: "No checksum published for \(asset.checksumName)."))
        }
        guard try Self.sha256(of: file) == expected else {
            throw ToolError.failed(String(localized: "Checksum mismatch — the download of \(asset.checksumName) was discarded."))
        }
    }

    /// Reads `<hash>  <name>` lines as written by `shasum`.
    static func checksum(for name: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let hash = parts.first, hash.count == 64, hash.allSatisfy(\.isHexDigit) else { continue }
            if parts.count == 1 || parts.last?.trimmingCharacters(in: CharacterSet(charactersIn: "*")) == name {
                return hash.lowercased()
            }
        }
        return nil
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func download(_ source: URL, to destination: URL,
                                 progress: @escaping @Sendable (Double) -> Void) async throws {
        let holder = Mutex<(task: URLSessionDownloadTask?, observation: NSKeyValueObservation?)>((nil, nil))
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                var request = URLRequest(url: source, timeoutInterval: 60)
                request.setValue("VideoDownloader", forHTTPHeaderField: "User-Agent")
                let task = URLSession.shared.downloadTask(with: request) { temporary, response, error in
                    holder.withLock { $0.observation = nil }
                    if let error { return continuation.resume(throwing: error) }
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        return continuation.resume(throwing: ToolError.failed(
                            String(localized: "Update server answered with status \(http.statusCode).")))
                    }
                    guard let temporary else { return continuation.resume(throwing: URLError(.badServerResponse)) }
                    // The temporary file disappears when this closure returns.
                    continuation.resume(with: Result { try FileManager.default.moveItem(at: temporary, to: destination) })
                }
                let observation = task.progress.observe(\.fractionCompleted) { value, _ in
                    progress(value.fractionCompleted)
                }
                holder.withLock { $0 = (task, observation) }
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: {
            holder.withLock { $0.task?.cancel() }
        }
    }
}
