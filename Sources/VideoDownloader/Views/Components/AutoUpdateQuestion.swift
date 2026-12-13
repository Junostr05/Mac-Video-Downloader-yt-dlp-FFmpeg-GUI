import SwiftUI

/// Asked once, at the first launch: may engine updates install themselves?
struct AutoUpdateQuestion: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Install engine updates automatically?")
                .font(.title2.bold())
            Text("Video Downloader works with three engines: yt-dlp, FFmpeg and Deno. With automatic installation, the app fetches new versions when it starts and checks them before use.")
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                Text("Without it, updates are only announced. If you don’t install them:")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                consequence("play.slash", "Websites such as YouTube change often. Downloads will start to fail.")
                consequence("arrow.down.right.circle", "High resolutions and some formats can go missing.")
                consequence("lock.open", "Bug fixes and security fixes for the engines don’t reach you.")
            }

            Text("One update of all engines is about 135 MB. You can change this any time under Settings → Engines.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("I’ll Do It Myself") { answer(false) }
                    .keyboardShortcut(.cancelAction)
                Button("Install Automatically") { answer(true) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 480)
    }

    private func answer(_ automatic: Bool) {
        Task { await model.tools.chooseAutoInstall(automatic) }
    }

    private func consequence(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.orange)
        }
    }
}
