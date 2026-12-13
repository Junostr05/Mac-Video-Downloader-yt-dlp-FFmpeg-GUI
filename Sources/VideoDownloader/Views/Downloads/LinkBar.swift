import SwiftUI

/// The primary input: paste or type links, then download.
struct LinkBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model
        let count = model.links.count
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Video or playlist link", text: $model.linkText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .focused($focused)
                        .onSubmit { model.submit() }
                        .accessibilityLabel("Link")
                    if !model.linkText.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { model.linkText = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minHeight: 36)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))

                PasteButton(payloadType: String.self) { strings in
                    let text = strings.joined(separator: "\n")
                    Task { @MainActor in model.offer(text) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.large)

                Button {
                    model.submit()
                } label: {
                    Label(count > 1 ? "Download \(count)" : "Download", systemImage: "arrow.down")
                        .fontWeight(.medium)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(count == 0)
                .help("Add to the queue with the current options (⌘↩)")
            }
        }
        .onChange(of: model.linkFocusRequest) { focused = true }
        .onAppear { focused = true }
    }
}
