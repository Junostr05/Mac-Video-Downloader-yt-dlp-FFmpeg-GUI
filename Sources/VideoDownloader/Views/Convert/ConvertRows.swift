import SwiftUI

private func symbol(for url: URL) -> String {
    switch MediaKind.of(url) {
    case .video: "film"
    case .audio: "waveform"
    case .image: "photo"
    case .other: "doc"
    }
}

struct StagedFileRow: View {
    let file: StagedFile
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(file: file.url, symbol: symbol(for: file.url), width: 72)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(file.info?.summary ?? file.url.pathExtension.uppercased())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button("Remove", systemImage: "xmark.circle") { model.convert.unstage([file.id]) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
                .help("Remove from the list")
        }
        .padding(.vertical, 4)
        .help(file.url.path)
    }
}

struct ConvertRow: View {
    let job: ConvertJob
    var showLog: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(file: job.state.isFinished ? (job.outputURL ?? job.input) : job.input,
                      symbol: symbol(for: job.input), width: 72)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.outputURL?.lastPathComponent ?? job.input.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(job.options.operation.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                status
            }
            Spacer(minLength: 8)
            actions
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
        }
        .padding(.vertical, 6)
        .help(job.input.path)
    }

    @ViewBuilder private var status: some View {
        switch job.state {
        case .queued:
            line(model.convert.isPaused ? String(localized: "Paused") : String(localized: "Waiting"), "clock")
        case .preparing:
            progress(nil, String(localized: "Preparing…"))
        case .running:
            progress(job.fraction, detail(String(localized: "Converting…")))
        case .processing(let step):
            progress(job.fraction, detail(step))
        case .completed:
            line(String(localized: "Completed"), "checkmark.circle.fill", .green)
        case .skipped(let reason):
            line(reason, "forward.circle.fill", .orange)
        case .failed(let message):
            line(message, "exclamationmark.triangle.fill", .red).help(message)
        case .cancelled:
            line(String(localized: "Cancelled"), "minus.circle")
        }
    }

    private func detail(_ step: String) -> String {
        var parts = [step]
        if let fraction = job.fraction { parts.append(fraction.formatted(.percent.precision(.fractionLength(0)))) }
        if let speed = job.speed, speed > 0 {
            parts.append("\(speed.formatted(.number.precision(.fractionLength(1))))×")
        }
        if let eta = job.eta, eta > 0 { parts.append(Format.remaining(eta)) }
        return parts.joined(separator: " · ")
    }

    private func progress(_ fraction: Double?, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .accessibilityLabel(job.input.lastPathComponent)
            Text(text).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func line(_ text: String, _ symbol: String, _ tint: Color = .secondary) -> some View {
        Label {
            Text(text).lineLimit(1).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .font(.caption)
    }

    @ViewBuilder private var actions: some View {
        if !job.state.isFinished {
            Button("Cancel", systemImage: "xmark.circle") { model.convert.cancel(job) }
                .help("Cancel this conversion")
        } else if let output = job.outputURL {
            Button("Show in Finder", systemImage: "magnifyingglass.circle") {
                NSWorkspace.shared.activateFileViewerSelecting([output])
            }
            .help("Show in Finder")
        } else {
            Button("Convert Again", systemImage: "arrow.clockwise.circle") { model.convert.retry(job) }
                .help("Convert again")
            Button("Show Log", systemImage: "doc.text.magnifyingglass", action: showLog)
                .help("Show the engine output")
        }
    }
}
