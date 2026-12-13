import Foundation
import Observation

@Observable @MainActor
final class DownloadJob: Identifiable {
    let id: UUID
    let url: String
    let options: DownloadOptions
    let added: Date

    var title: String
    var uploader: String?
    var duration: Double?
    var thumbnail: URL?
    var height: Int?
    var converts: Bool?
    var state: JobState = .queued
    var fraction: Double?
    var speed: Double = 0
    var eta: Double?
    var size: Int64 = 0
    var outputPath: String?
    var log: [String] = []

    init(id: UUID = UUID(), url: String, options: DownloadOptions, title: String? = nil, added: Date = .now) {
        self.id = id
        self.url = url
        self.options = options
        self.title = title ?? url
        self.added = added
    }

    var outputURL: URL? { outputPath.map { URL(filePath: $0) } }

    var existingFile: URL? {
        outputURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    func appendLog(_ line: String) {
        log.append(line)
        if log.count > 2000 { log.removeFirst(500) }
    }

    func resetForRetry() {
        state = .queued
        fraction = nil
        speed = 0
        eta = nil
        log = []
    }

    struct Record: Codable {
        var id: UUID
        var url: String
        var options: DownloadOptions
        var added: Date
        var title: String
        var uploader: String?
        var duration: Double?
        var thumbnail: URL?
        var height: Int?
        var converts: Bool?
        var state: JobState
        var size: Int64
        var outputPath: String?
    }

    var record: Record {
        Record(id: id, url: url, options: options, added: added, title: title, uploader: uploader,
               duration: duration, thumbnail: thumbnail, height: height, converts: converts, state: state,
               size: size, outputPath: outputPath)
    }

    convenience init(record r: Record) {
        self.init(id: r.id, url: r.url, options: r.options, title: r.title, added: r.added)
        uploader = r.uploader
        duration = r.duration
        thumbnail = r.thumbnail
        height = r.height
        converts = r.converts
        size = r.size
        outputPath = r.outputPath
        state = r.state.isFinished ? r.state : .cancelled
    }
}
