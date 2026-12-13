import SwiftUI

struct DownloadRow: View {
    let job: DownloadJob
    var showLog: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(remote: job.thumbnail, file: job.thumbnail == nil ? job.outputURL : nil,
                      symbol: job.options.quality.isAudioOnly ? "waveform" : "film")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(job.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if job.converts == true {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                            .help(job.state == .completed ? String(localized: "Converted to H.264.")
                                  : String(localized: "Will be converted to H.264, which takes longer."))
                            .accessibilityLabel("Converted to H.264.")
                    }
                }
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                status
            }
            Spacer(minLength: 8)
            actions
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .imageScale(.large)
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
        .modifier(FileDrag(url: job.state == .completed ? job.outputURL : nil))
        .help(job.url)
    }

    private var details: String {
        var parts: [String] = []
        if let uploader = job.uploader { parts.append(uploader) }
        if let duration = job.duration { parts.append(Format.duration(duration)) }
        if job.options.quality.isAudioOnly {
            parts.append(job.options.audioFormat.label)
        } else if let height = job.height {
            parts.append("\(height)p")
        }
        if parts.isEmpty { parts.append(job.options.quality.label) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var status: some View {
        switch job.state {
        case .queued:
            statusText(model.downloads.isPaused ? String(localized: "Paused") : String(localized: "Waiting"),
                       "clock")
        case .preparing:
            progress(nil, String(localized: "Preparing…"))
        case .running:
            progress(job.fraction, transferText)
        case .processing(let step):
            progress(job.fraction, step)
        case .completed:
            if job.existingFile == nil {
                statusText(String(localized: "Completed — the file has been moved or deleted"), "questionmark.folder")
            } else {
                statusText(job.size > 0 ? String(localized: "Completed · \(Format.bytes(job.size))")
                                        : String(localized: "Completed"),
                           "checkmark.circle.fill", .green)
            }
        case .skipped(let reason):
            statusText(reason, "forward.circle.fill", .orange)
        case .failed(let message):
            HStack(spacing: 8) {
                statusText(message, "exclamationmark.triangle.fill", .red)
                    .help(message)
                recovery(for: message)
            }
        case .cancelled:
            statusText(String(localized: "Cancelled"), "minus.circle")
        }
    }

    private var transferText: String {
        var parts: [String] = []
        if let fraction = job.fraction { parts.append(fraction.formatted(.percent.precision(.fractionLength(0)))) }
        if job.speed > 0 { parts.append(Format.speed(job.speed)) }
        if let eta = job.eta, eta > 0 { parts.append(Format.remaining(eta)) }
        return parts.isEmpty ? String(localized: "Downloading…") : parts.joined(separator: " · ")
    }

    private func progress(_ fraction: Double?, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .accessibilityLabel(job.title)
            Text(text)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func statusText(_ text: String, _ symbol: String, _ tint: Color = .secondary) -> some View {
        Label {
            Text(text).lineLimit(1).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .font(.caption)
    }

    @ViewBuilder private func recovery(for message: String) -> some View {
        switch FailureHint.of(message) {
        case .updateEngine where model.tools.hasUpdate(.ytdlp):
            Button("Update yt-dlp and Retry") {
                Task {
                    await model.tools.install(.ytdlp)
                    model.downloads.retry(job)
                }
            }
            .controlSize(.small)
            .disabled(model.tools[.ytdlp].activity != .idle)
        case .installDeno:
            Button("Install Deno…") {
                model.settingsTab = .engines
                openSettings()
            }
            .controlSize(.small)
        case .signIn:
            Text("Choose your browser under “Cookies” in the options.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var actions: some View {
        if !job.state.isFinished {
            Button("Cancel", systemImage: "xmark.circle") { model.downloads.cancel(job) }
                .help("Cancel this download")
        } else if let file = job.existingFile {
            Button("Show in Finder", systemImage: "magnifyingglass.circle") {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
            .help("Show in Finder")
        } else {
            Button("Download Again", systemImage: "arrow.clockwise.circle") { model.downloads.retry(job) }
                .help("Download again")
            if job.state.isFailure {
                Button("Show Log", systemImage: "doc.text.magnifyingglass", action: showLog)
                    .help("Show the engine output")
            }
        }
    }
}

private struct FileDrag: ViewModifier {
    var url: URL?

    func body(content: Content) -> some View {
        if let url {
            content.draggable(url)
        } else {
            content
        }
    }
}
