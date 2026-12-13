import SwiftUI

struct WhatsNewSheet: View {
    let notes: [ReleaseNotes]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What’s New").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(notes) { release in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Version \(release.version)").font(.headline)
                            ForEach(release.items, id: \.self) { item in
                                Label(item, systemImage: "sparkle")
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 320)
            HStack {
                Spacer()
                Button("Continue") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
