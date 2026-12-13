import SwiftUI

/// Operation, parameters and the button that starts the work.
struct ConvertInspector: View {
    @Environment(AppModel.self) private var model
    @State private var namingPreset = false
    @State private var presetName = ""
    @State private var inspecting = false

    var body: some View {
        @Bindable var model = model
        let operation = model.convertOptions.operation

        Form {
            Section {
                // A pull-down menu, not a pop-up button: a pop-up opens around the
                // selected entry and pushes the first ones out of sight.
                Menu {
                    Picker("Action", selection: $model.convertOptions.operation) {
                        ForEach(OperationGroup.allCases) { group in
                            Section(group.label) {
                                ForEach(group.operations) { operation in
                                    Label(operation.label, systemImage: operation.symbol).tag(operation)
                                }
                            }
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Label(operation.label, systemImage: operation.symbol)
                }
                .accessibilityLabel("Action")
                .accessibilityValue(operation.label)
                Menu("Presets") {
                    Section("Built-in") {
                        ForEach(ConvertPreset.builtIns()) { preset in
                            Button(preset.name) { model.apply(preset) }
                        }
                    }
                    if !model.customPresets.isEmpty {
                        Section("My Presets") {
                            ForEach(model.customPresets) { preset in
                                Button(preset.name) { model.apply(preset) }
                            }
                        }
                    }
                    Divider()
                    Button("Save Current Settings…") {
                        presetName = ""
                        namingPreset = true
                    }
                    if !model.customPresets.isEmpty {
                        Menu("Delete Preset") {
                            ForEach(model.customPresets) { preset in
                                Button(preset.name, role: .destructive) { model.deletePreset(preset) }
                            }
                        }
                    }
                }
            }

            Section("Settings") {
                ConvertParameters(options: $model.convertOptions)
            }

            if operation != .inspect {
                Section("Destination") {
                    FolderPicker(title: "Save to", path: $model.convertOptions.outputDir)
                }
            }
        }
        .formStyle(.grouped)
        .safeAreaBar(edge: .bottom) { startBar }
        .alert("Save Preset", isPresented: $namingPreset) {
            TextField("Name", text: $presetName)
            Button("Save") { model.savePreset(named: presetName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the action and its settings, not the destination.")
        }
        .sheet(isPresented: $inspecting) {
            MediaInfoSheet(files: model.convert.staged.map(\.url))
        }
    }

    private var startBar: some View {
        let operation = model.convertOptions.operation
        let inspect = operation == .inspect
        let total = model.convert.staged.count
        let count = model.convert.matching(operation).count
        let skipped = total - count
        let problem: String? = if total == 0 {
            String(localized: "Add files to get started.")
        } else if count == 0 {
            String(localized: "None of these files work with this action.")
        } else {
            model.convertOptions.problem
        }

        return VStack(spacing: 8) {
            if let problem {
                note(problem)
            } else if skipped > 0 {
                note(String(localized: "Files that don’t fit this action stay in the list: \(skipped)"))
            }
            if skipped > 0 && operation != .compatible {
                Button("Make Everything Compatible Instead") {
                    model.convertOptions.operation = .compatible
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            Button {
                if inspect { inspecting = true } else { model.convert.start(options: model.convertOptions) }
            } label: {
                Label(inspect ? "Show Details"
                        : count > 1 ? "Convert \(count) Files" : "Convert",
                      systemImage: inspect ? "info.circle" : "wand.and.stars")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(problem != nil)
        }
        .padding(14)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }
}

/// Readable ffprobe output for the staged files.
struct MediaInfoSheet: View {
    let files: [URL]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var results: [URL: MediaFileInfo] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Media Details").font(.headline)
            List(files, id: \.self) { file in
                Section(file.lastPathComponent) {
                    if let info = results[file] {
                        if let container = info.container { LabeledContent("Container", value: container) }
                        if let duration = info.duration { LabeledContent("Duration", value: Format.duration(duration)) }
                        if let size = info.size { LabeledContent("Size", value: Format.bytes(size)) }
                        if let bitrate = info.bitrate {
                            LabeledContent("Bitrate", value: "\(bitrate / 1000) kbit/s")
                        }
                        ForEach(info.streams) { stream in
                            LabeledContent("\(stream.type.capitalized) · \(stream.codec)", value: stream.detail)
                        }
                    } else {
                        Text("Reading…").foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600, height: 460)
        .task {
            guard let ffprobe = await model.tools.readyPaths().ffprobe else { return }
            for file in files {
                results[file] = await FFprobe.probe(file, ffprobe: ffprobe) ?? MediaFileInfo()
            }
        }
    }
}
