import SwiftUI

struct LogContent: Identifiable {
    let id = UUID()
    var title: String
    var lines: () -> [String]
    var command: String?
}

/// Output of an engine run, with the equivalent terminal command.
struct LogSheet: View {
    let content: LogContent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let lines = content.lines()
        VStack(alignment: .leading, spacing: 12) {
            Text(content.title).font(.headline).lineLimit(2)
            if let command = content.command {
                Text(command)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
            ScrollView {
                Text(lines.isEmpty ? String(localized: "No output yet.") : lines.joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .defaultScrollAnchor(.bottom)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            HStack {
                Button("Copy Log") { Pasteboard.copy(lines.joined(separator: "\n")) }
                    .disabled(lines.isEmpty)
                if let command = content.command {
                    Button("Copy Command") { Pasteboard.copy(command) }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 680, height: 460)
    }
}

enum Pasteboard {
    @MainActor static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
