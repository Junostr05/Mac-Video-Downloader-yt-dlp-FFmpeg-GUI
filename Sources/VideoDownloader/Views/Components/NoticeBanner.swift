import SwiftUI

/// One-line notice with actions, shown under the link field.
struct NoticeBanner<Actions: View>: View {
    var symbol: String
    var tint: Color = .accentColor
    var text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            // No `fixedSize` here: it can blow up the window height on first layout.
            Text(text).font(.callout).lineLimit(3).help(text)
            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }
}

/// "A newer version of the app is on GitHub."
struct AppUpdateBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let release = model.appUpdate.available, !model.appUpdate.dismissed {
            NoticeBanner(symbol: "sparkles", text: String(localized: "Version \(release.version) is available.")) {
                Button("Get Update") { openURL(release.page) }
                    .buttonStyle(.borderedProminent)
                Button("Later") { model.appUpdate.dismissed = true }
            }
        }
    }
}
