import Foundation

struct AppPackage: Equatable, Sendable {
    var url: URL
    var sha256: String

    static func parse(_ data: Data, version: String) throws -> AppPackage {
        struct Release: Decodable {
            struct Asset: Decodable {
                var name: String
                var digest: String?
                var browser_download_url: URL
            }
            var assets: [Asset]
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard let asset = release.assets.first(where: { $0.name == "Video-Downloader-\(version).dmg" }),
              let digest = asset.digest, digest.hasPrefix("sha256:"),
              asset.browser_download_url.scheme == "https", asset.browser_download_url.host() == "github.com"
        else {
            throw ToolError.failed(String(localized: "This release has no installable download."))
        }
        return AppPackage(url: asset.browser_download_url, sha256: String(digest.dropFirst(7)).lowercased())
    }
}

struct AppInstaller: Sendable {
    var bundle: URL
    var identifier: String

    var canReplace: Bool {
        bundle.pathExtension == "app"
            && !bundle.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: bundle.path)
            && FileManager.default.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    func install(_ image: URL, of package: AppPackage, version: String) async throws {
        guard try ToolInstaller.sha256(of: image) == package.sha256 else {
            throw ToolError.failed(String(localized: "The update doesn’t match its checksum and was discarded."))
        }
        let files = FileManager.default
        let scratch = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: bundle, create: true)
        defer { try? files.removeItem(at: scratch) }
        let volume = files.temporaryDirectory.appending(path: "update-volume-\(UUID().uuidString)",
                                                        directoryHint: .isDirectory)
        let staged = scratch.appending(path: bundle.lastPathComponent, directoryHint: .isDirectory)
        try files.createDirectory(at: volume, withIntermediateDirectories: true)

        try await run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen",
                                           "-mountpoint", volume.path, image.path])
        let copied: Result<Void, Error>
        do {
            guard let name = try files.contentsOfDirectory(atPath: volume.path).first(where: { $0.hasSuffix(".app") })
            else { throw damaged }
            try await run("/usr/bin/ditto", [volume.appending(path: name).path, staged.path])
            copied = .success(())
        } catch {
            copied = .failure(error)
        }
        try? await run("/usr/bin/hdiutil", ["detach", "-quiet", volume.path])
        rmdir(volume.path)
        try copied.get()

        try await verify(staged, version: version)
        _ = try files.replaceItemAt(bundle, withItemAt: staged, options: .usingNewMetadataOnly)
    }

    static func reopenAfterExit(_ bundle: URL, process id: Int32) throws {
        let waiter = Process()
        waiter.executableURL = URL(filePath: "/bin/sh")
        waiter.arguments = ["-c", "while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$1\"",
                            String(id), bundle.path]
        try waiter.run()
    }

    private var damaged: ToolError {
        .failed(String(localized: "The downloaded update is damaged."))
    }

    private func verify(_ app: URL, version: String) async throws {
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == identifier,
              info?["CFBundleShortVersionString"] as? String == version else { throw damaged }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        if let minimum = info?["LSMinimumSystemVersion"] as? String,
           Version.isNewer(minimum, than: "\(system.majorVersion).\(system.minorVersion)") {
            throw ToolError.failed(String(localized: "This update needs macOS \(minimum) or later."))
        }
        try await run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
    }

    private func run(_ tool: String, _ arguments: [String]) async throws {
        let result = try await ProcessRunner.capture(URL(filePath: tool), arguments)
        guard result.status == 0 else { throw damaged }
    }
}
