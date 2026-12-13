import Foundation

struct ReleaseAsset: Sendable, Equatable {
    /// Executable this asset provides.
    var executable: String
    var url: URL
    var checksumURL: URL
    /// File name as listed in the checksum file.
    var checksumName: String
    var isZip: Bool
}

struct ToolRelease: Sendable, Equatable {
    var version: String
    var assets: [ReleaseAsset]
}

protocol ReleaseSource: Sendable {
    func latest(of tool: Tool) async throws -> ToolRelease
}

/// Looks up the newest releases without any API key or rate limit: every provider
/// answers a "latest" URL with a redirect that names the version.
struct OnlineReleaseSource: ReleaseSource {

    func latest(of tool: Tool) async throws -> ToolRelease {
        switch tool {
        case .ytdlp:
            let repo = "https://github.com/yt-dlp/yt-dlp/releases"
            let version = try await tag(of: repo)
            let base = "\(repo)/download/\(version)/"
            return ToolRelease(version: version, assets: [ReleaseAsset(
                executable: "yt-dlp_macos",
                url: try url(base + "yt-dlp_macos"),
                checksumURL: try url(base + "SHA2-256SUMS"),
                checksumName: "yt-dlp_macos", isZip: false)])

        case .deno:
            let repo = "https://github.com/denoland/deno/releases"
            let tagName = try await tag(of: repo)
            let file = "deno-aarch64-apple-darwin.zip"
            let base = "\(repo)/download/\(tagName)/"
            return ToolRelease(
                version: tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName,
                assets: [ReleaseAsset(
                    executable: "deno",
                    url: try url(base + file),
                    checksumURL: try url(base + file + ".sha256sum"),
                    checksumName: file, isZip: true)])

        case .ffmpeg:
            var assets: [ReleaseAsset] = []
            var versions: [String] = []
            for name in tool.executables {
                let file = try await redirect(from: url(
                    "https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/\(name).zip"))
                // …/download/macos/arm64/1795207104_9.1/ffmpeg.zip
                let folder = file.deletingLastPathComponent().lastPathComponent
                guard let version = folder.split(separator: "_").last, folder.contains("_") else {
                    throw ToolError.failed(String(localized: "Unexpected answer from the FFmpeg server."))
                }
                versions.append(String(version))
                assets.append(ReleaseAsset(
                    executable: name, url: file,
                    checksumURL: try url(file.absoluteString + ".sha256"),
                    checksumName: "\(name).zip", isZip: true))
            }
            guard let version = versions.first, versions.allSatisfy({ $0 == version }) else {
                throw ToolError.failed(String(localized: "A new FFmpeg release is still being published. Try again later."))
            }
            return ToolRelease(version: version, assets: assets)
        }
    }

    private func url(_ string: String) throws -> URL {
        guard let url = URL(string: string) else { throw URLError(.badURL) }
        return url
    }

    private func tag(of releases: String) async throws -> String {
        let target = try await redirect(from: url(releases + "/latest"))
        guard target.pathComponents.dropLast().last == "tag" else {
            throw ToolError.failed(String(localized: "Could not determine the latest version."))
        }
        return target.lastPathComponent
    }

    /// The `Location` of a redirecting URL, without following it.
    private func redirect(from url: URL) async throws -> URL {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("VideoDownloader", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: request, delegate: StopRedirects())
        guard let http = response as? HTTPURLResponse, (300..<400).contains(http.statusCode),
              let location = http.value(forHTTPHeaderField: "Location"),
              let target = URL(string: location, relativeTo: url)?.absoluteURL,
              target.scheme == "https" else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ToolError.failed(String(localized: "Update server answered with status \(code)."))
        }
        return target
    }

    private final class StopRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
