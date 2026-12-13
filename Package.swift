// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "VideoDownloader",
    defaultLocalization: "en",
    platforms: [.macOS("15.5")],
    targets: [
        .executableTarget(name: "VideoDownloader", path: "Sources/VideoDownloader"),
        .testTarget(name: "VideoDownloaderTests",
                    dependencies: ["VideoDownloader"],
                    path: "Tests/VideoDownloaderTests")
    ],
    swiftLanguageModes: [.v6]
)
