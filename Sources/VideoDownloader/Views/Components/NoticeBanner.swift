import SwiftUI

struct NoticeBanner<Actions: View>: View {
    var symbol: String
    var tint: Color = .accentColor
    var text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).font(.callout).lineLimit(3).help(text)
            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }
}

struct AppUpdateBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        let update = model.appUpdate
        if let release = update.available, !update.dismissed {
            switch update.installation {
            case .downloading(let fraction):
                NoticeBanner(symbol: "arrow.down.app",
                             text: String(localized: "Downloading version \(release.version)…")) {
                    ProgressView(value: fraction).frame(width: 120)
                }
            case .installing:
                NoticeBanner(symbol: "arrow.down.app",
                             text: String(localized: "Installing version \(release.version)…")) {
                    ProgressView().controlSize(.small)
                }
            case nil:
                NoticeBanner(symbol: update.installError == nil ? "sparkles" : "exclamationmark.triangle",
                             tint: update.installError == nil ? .accentColor : .orange,
                             text: update.installError
                                 ?? String(localized: "Version \(release.version) is available.")) {
                    if update.canInstall {
                        Button("Install Update") { Task { await model.installAppUpdate() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.activeCount > 0)
                            .help(model.activeCount > 0
                                  ? String(localized: "Finish running downloads and conversions first.")
                                  : String(localized: "Downloads the new version, installs it and restarts the app."))
                    }
                    if !update.canInstall || update.installError != nil {
                        Button("Get Update") { openURL(release.page) }
                    }
                    Button("Later") { update.dismissed = true }
                }
            }
        }
    }
}
