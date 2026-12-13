import SwiftUI

struct PreviewCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.expandingPlaylists > 0 {
            status { Text("Reading playlist…") }
        }
        switch model.preview {
        case .idle:
            EmptyView()
        case .loading:
            status { Text("Checking link…") }
        case .failed(_, let message):
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                Text(message).lineLimit(2).textSelection(.enabled)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        case .loaded(_, let media):
            card(media)
        }
    }

    private func status(@ViewBuilder _ text: () -> Text) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            text()
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func card(_ media: MediaPreview) -> some View {
        HStack(spacing: 12) {
            Thumbnail(remote: media.thumbnail, symbol: media.isPlaylist ? "list.and.film" : "film", width: 112)
            VStack(alignment: .leading, spacing: 3) {
                Text(media.title).font(.headline).lineLimit(2)
                Text(details(media)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                if model.options.wantsH264 && media.needsConversion(cap: model.options.quality.heightCap) {
                    Label {
                        Text("Will be converted to H.264, which takes longer.")
                    } icon: {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    }
                    .font(.caption)
                }
                if let note = note(media) {
                    Label(note, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func details(_ media: MediaPreview) -> String {
        var parts: [String] = []
        if let uploader = media.uploader { parts.append(uploader) }
        if media.isPlaylist {
            parts.append(String(localized: "Playlist with \(media.entries.count) videos"))
        } else {
            if let duration = media.duration { parts.append(Format.duration(duration)) }
            if let best = media.heights.first { parts.append(String(localized: "up to \(best)p")) }
        }
        return parts.joined(separator: " · ")
    }

    private func note(_ media: MediaPreview) -> String? {
        guard let wanted = model.options.quality.heightCap, let best = media.heights.first, best < wanted
        else { return nil }
        return String(localized: "This video is only available up to \(best)p.")
    }
}
