import Foundation
import Observation

/// A file waiting to be converted; probes itself so the row can describe it.
@Observable @MainActor
final class StagedFile: Identifiable {
    let id = UUID()
    let url: URL
    var info: MediaFileInfo?
    init(url: URL) { self.url = url }
}

@Observable @MainActor
final class ConvertJob: Identifiable {
    let id = UUID()
    let input: URL
    let options: ConvertOptions

    var state: JobState = .queued
    var fraction: Double?
    var speed: Double?
    var eta: Double?
    var outputPath: String?
    var log: [String] = []

    init(input: URL, options: ConvertOptions) {
        self.input = input
        self.options = options
    }

    var outputURL: URL? { outputPath.map { URL(filePath: $0) } }

    func appendLog(_ line: String) {
        log.append(line)
        if log.count > 2000 { log.removeFirst(500) }
    }
}
