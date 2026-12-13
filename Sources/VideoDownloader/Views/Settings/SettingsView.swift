import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralSettings()
            }
            Tab("Engines", systemImage: "arrow.triangle.2.circlepath", value: .engines) {
                EngineSettings()
            }
        }
        .frame(width: 560)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        @Bindable var downloads = model.downloads
        @Bindable var convert = model.convert
        Form {
            Section("Folders") {
                FolderPicker(title: "Downloads", path: $model.options.outputDir)
                FolderPicker(title: "Converted files", path: $model.convertOptions.outputDir)
            }
            Section {
                Stepper("Simultaneous downloads: \(downloads.maxConcurrent)",
                        value: $downloads.maxConcurrent, in: 1...6)
                Stepper("Simultaneous conversions: \(convert.maxConcurrent)",
                        value: $convert.maxConcurrent, in: 1...4)
            } header: {
                Text("Performance")
            } footer: {
                Text("One or two conversions at a time are usually fastest.")
            }
            Section("App Updates") {
                @Bindable var appUpdate = model.appUpdate
                Toggle("Check for new app versions at launch", isOn: $appUpdate.checkAtLaunch)
                    .help("Asks GitHub for the latest release. Nothing is installed until you click.")
                LabeledContent("Installed version") {
                    Text(appUpdate.currentVersion ?? "–").textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct EngineSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var tools = model.tools
        Form {
            ForEach(Tool.allCases) { tool in
                Section { EngineRow(tool: tool) }
            }
            Section {
                Toggle("Check for updates when the app starts", isOn: $tools.autoCheck)
                Toggle("Install updates automatically", isOn: $tools.autoInstall)
                HStack {
                    if let checked = tools.lastChecked {
                        Text("Last checked: \(checked.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Check Now") { Task { await tools.checkForUpdates() } }
                        .disabled(tools.isWorking)
                    Button("Update All") { Task { await tools.installAll() } }
                        .disabled(tools.updatable.isEmpty || tools.isWorking)
                }
            } footer: {
                Text("Updates are verified with their published SHA-256 checksum and stored in your Library. The app itself is not modified.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct EngineRow: View {
    let tool: Tool
    @Environment(AppModel.self) private var model

    var body: some View {
        let state = model.tools[tool]
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.name).font(.headline)
                    Text(tool.purpose).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                action(state)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    Text("Installed").foregroundStyle(.secondary)
                    if let installation = state.installation {
                        Text("\(installation.version ?? "…") · \(installation.source.label)")
                            .textSelection(.enabled)
                            .help(installation.primary?.path ?? "")
                    } else {
                        Text("Not installed").foregroundStyle(.orange)
                    }
                }
                GridRow {
                    Text("Latest").foregroundStyle(.secondary)
                    Text(state.latest?.version ?? "–")
                }
            }
            .font(.callout)
            if case .downloading(let fraction) = state.activity {
                ProgressView(value: fraction).accessibilityLabel(tool.name)
            }
            if let error = state.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private func action(_ state: ToolManager.State) -> some View {
        switch state.activity {
        case .checking:
            ProgressView().controlSize(.small)
        case .downloading(let fraction):
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .waitingForJobs:
            Text("Waiting for current work…").foregroundStyle(.secondary)
        case .idle:
            HStack {
                if state.hasManagedCopy && state.hasFallback {
                    Button("Revert") { Task { await model.tools.revert(tool) } }
                        .help("Delete the downloaded copy and use the version that came with the app or your Mac.")
                        .disabled(model.activeCount > 0)
                }
                if model.tools.hasUpdate(tool) {
                    Button(state.installation == nil ? "Install" : "Update") {
                        Task { await model.tools.install(tool) }
                    }
                    .buttonStyle(.borderedProminent)
                } else if state.installation == nil {
                    Button("Install") { Task { await model.tools.install(tool) } }
                } else if state.latest != nil {
                    Label("Up to date", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
