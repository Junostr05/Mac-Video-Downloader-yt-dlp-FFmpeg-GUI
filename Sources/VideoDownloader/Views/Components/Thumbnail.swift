import QuickLookThumbnailing
import SwiftUI

/// 16:9 artwork for a download or file, with a symbol while there is none.
struct Thumbnail: View {
    var remote: URL?
    var file: URL?
    var symbol: String
    var width: CGFloat = 96

    @Environment(\.displayScale) private var scale
    @State private var fileImage: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
            if let remote {
                AsyncImage(url: remote) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            } else if let fileImage {
                Image(decorative: fileImage, scale: scale).resizable().scaledToFill()
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: file) {
            guard remote == nil, let file else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: file, size: CGSize(width: width, height: width * 9 / 16),
                scale: scale, representationTypes: .thumbnail)
            fileImage = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
        }
    }
}
