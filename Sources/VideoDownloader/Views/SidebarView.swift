import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            Section("Downloads") {
                row(.all, badge: 0)
                row(.active, badge: model.downloads.jobs.count { !$0.state.isFinished })
                row(.completed, badge: 0)
                row(.failed, badge: model.downloads.jobs.count { $0.state.isFailure })
            }
            Section("Tools") {
                row(.convert, badge: model.convert.staged.count + model.convert.jobs.count { !$0.state.isFinished })
            }
        }
        .safeAreaInset(edge: .bottom) { engineStatus }
    }

    private func row(_ item: SidebarItem, badge: Int) -> some View {
        Label(item.label, systemImage: item.symbol)
            .badge(badge)
            .tag(item)
    }

    private var engineStatus: some View {
        let tools = model.tools
        let updates = tools.updatable.count
        let text: String
        let symbol: String
        let updating = Tool.allCases.contains {
            switch tools[$0].activity {
            case .downloading, .waitingForJobs: true
            default: false
            }
        }
        if updating {
            text = String(localized: "Updating engines…")
            symbol = "arrow.down.app"
        } else if tools.isWorking {
            text = String(localized: "Checking engines…")
            symbol = "arrow.triangle.2.circlepath"
        } else if !tools.missing.isEmpty {
            text = String(localized: "Engine missing")
            symbol = "exclamationmark.triangle"
        } else if updates > 0 {
            text = String(localized: "Updates available: \(updates)")
            symbol = "arrow.down.app"
        } else if tools.lastChecked != nil && Tool.allCases.allSatisfy({ tools[$0].error == nil }) {
            text = String(localized: "Engines up to date")
            symbol = "checkmark.seal"
        } else {
            text = String(localized: "Engines")
            symbol = "gearshape.2"
        }
        return Button {
            model.settingsTab = .engines
            openSettings()
        } label: {
            Label(text, systemImage: symbol)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .help("Show engine versions and updates")
    }
}
