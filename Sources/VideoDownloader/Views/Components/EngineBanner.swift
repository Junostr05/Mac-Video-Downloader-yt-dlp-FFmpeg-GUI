import SwiftUI

/// Tells the user about missing or outdated engines and fixes them in one click.
struct EngineBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let tools = model.tools
        let missing = tools.missing
        let updates = tools.updatable
        let working = Tool.allCases.filter {
            switch tools[$0].activity {
            case .downloading, .waitingForJobs: true
            default: false
            }
        }

        if !working.isEmpty {
            banner(symbol: "arrow.down.app", text: progressText(working)) {
                ProgressView().controlSize(.small)
            }
        } else if tools.isReady && !missing.isEmpty {
            banner(symbol: "exclamationmark.triangle.fill", tint: .orange, text: missingText(missing)) {
                Button("Install") {
                    Task { for tool in missing { await tools.install(tool) } }
                }
                Button("Details…") { openEngines() }
            }
        } else if !updates.isEmpty && !model.updateBannerDismissed {
            let list = updates.map { "\($0.name) \(tools[$0].latest?.version ?? "")" }.joined(separator: ", ")
            banner(symbol: "arrow.down.app", text: String(localized: "Updates available: \(list)")) {
                Button("Update All") { Task { await tools.installAll() } }
                    .buttonStyle(.borderedProminent)
                Button("Later") { model.updateBannerDismissed = true }
            }
        } else if let failed = Tool.allCases.first(where: { tools[$0].error != nil && tools[$0].latest != nil }) {
            banner(symbol: "exclamationmark.triangle.fill", tint: .orange,
                   text: "\(failed.name): \(tools[failed].error ?? "")") {
                Button("Details…") { openEngines() }
            }
        }
    }

    private func openEngines() {
        model.settingsTab = .engines
        openSettings()
    }

    private func missingText(_ missing: [Tool]) -> String {
        if missing == [.deno] {
            return String(localized: "YouTube needs Deno. Without it, many formats are unavailable.")
        }
        return String(localized: "Not installed: \(missing.map(\.name).joined(separator: ", "))")
    }

    private func progressText(_ tools: [Tool]) -> String {
        tools.map { tool in
            switch model.tools[tool].activity {
            case .downloading(let fraction):
                "\(tool.name) \(fraction.formatted(.percent.precision(.fractionLength(0))))"
            case .waitingForJobs:
                String(localized: "\(tool.name) installs after the current work")
            default:
                tool.name
            }
        }
        .joined(separator: " · ")
    }

    private func banner(symbol: String, tint: Color = .accentColor, text: String,
                        @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).font(.callout).lineLimit(3).help(text)
            Spacer(minLength: 8)
            actions()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
    }
}
