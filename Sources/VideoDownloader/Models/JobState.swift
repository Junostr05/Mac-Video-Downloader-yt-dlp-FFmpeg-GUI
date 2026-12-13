import Foundation

/// Lifecycle shared by downloads and conversions.
enum JobState: Equatable, Sendable, Codable {
    case queued
    case preparing
    case running
    case processing(String)
    case completed
    /// Finished without producing new output (already archived, copied unchanged).
    case skipped(String)
    case failed(String)
    case cancelled

    var isFinished: Bool {
        switch self {
        case .completed, .skipped, .failed, .cancelled: true
        default: false
        }
    }

    var isActive: Bool {
        switch self {
        case .preparing, .running, .processing: true
        default: false
        }
    }

    var isFailure: Bool {
        if case .failed = self { true } else { false }
    }
}
