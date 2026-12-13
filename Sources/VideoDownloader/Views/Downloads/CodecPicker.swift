import SwiftUI

struct CodecPicker: View {
    @Binding var selection: CodecPreset
    @State private var isShown = false

    var body: some View {
        LabeledContent("Codec") {
            Button {
                isShown.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(selection.label)
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Codec")
            .accessibilityValue(selection.label)
            .popover(isPresented: $isShown, arrowEdge: .leading) { choices }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(CodecPreset.allCases) { codec in
                Button {
                    selection = codec
                    isShown = false
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "checkmark")
                            .opacity(codec == selection ? 1 : 0)
                        Text(codec.label)
                            .fontWeight(.semibold)
                            .frame(width: 110, alignment: .leading)
                        Text(codec.explanation)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(8)
                    .background(.quaternary.opacity(codec == selection ? 0.6 : 0), in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(codec == selection ? .isSelected : [])
            }
        }
        .multilineTextAlignment(.leading)
        .padding(10)
        .frame(width: 440)
    }
}
