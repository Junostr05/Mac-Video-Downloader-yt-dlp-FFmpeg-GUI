import SwiftUI
import UniformTypeIdentifiers

struct ConvertParameters: View {
    @Binding var options: ConvertOptions

    var body: some View {
        switch options.operation {
        case .compatible:
            Picker("Quality", selection: $options.compatibleQuality) {
                ForEach(CompatibleQuality.allCases) { Text($0.label).tag($0) }
            }
            accelerationToggle
            hint("Photos become JPEG, videos H.264 MP4, audio AAC. Nothing is upscaled.")

        case .transcode:
            transcode

        case .convertImage:
            Picker("Format", selection: $options.imageFormat) {
                ForEach(ImageFormat.allCases) { Text($0.label).tag($0) }
            }
            if options.imageFormat.usesQuality {
                LabeledContent("Quality: \(options.imageQuality)") {
                    Slider(value: integer($options.imageQuality), in: 1...100)
                        .labelsHidden()
                }
            }
            TextField("Maximum width in pixels", value: $options.imageMaxWidth, format: .number.grouping(.never))
            hint("0 keeps the original size.")

        case .trim:
            times
            Toggle("Fast, without re-encoding", isOn: $options.trimLossless)
            if !options.trimLossless { accelerationToggle }
            hint("Fast cuts start at the nearest keyframe. Turn off for frame accuracy.")

        case .resize:
            Picker("Height", selection: $options.resizeHeight) {
                ForEach(heights, id: \.self) { Text("\($0)p").tag($0) }
            }
            accelerationToggle
            hint("The width follows the aspect ratio.")

        case .crop:
            Picker("Mode", selection: $options.cropMode) {
                ForEach(CropMode.allCases) { Text($0.label).tag($0) }
            }
            if options.cropMode == .manual {
                number("Width", $options.cropW)
                number("Height", $options.cropH)
                number("From left", $options.cropX)
                number("From top", $options.cropY)
            }
            accelerationToggle

        case .rotate:
            Picker("Direction", selection: $options.rotate) {
                ForEach(RotateMode.allCases) { Text($0.label).tag($0) }
            }
            accelerationToggle

        case .speed:
            Picker("Speed", selection: $options.speedFactor) {
                ForEach(speeds, id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
            accelerationToggle
            hint("The pitch of the audio is preserved.")

        case .extractAudio:
            audio(allowCopy: false)

        case .normalizeAudio:
            Picker("Target", selection: $options.targetLUFS) {
                Text("−14 LUFS (music streaming)").tag(-14.0)
                Text("−16 LUFS (web and podcasts)").tag(-16.0)
                Text("−23 LUFS (broadcast)").tag(-23.0)
                if ![-14, -16, -23].contains(options.targetLUFS) {
                    Text("\(Int(options.targetLUFS)) LUFS").tag(options.targetLUFS)
                }
            }

        case .gain:
            Stepper("Volume: \(String(format: "%+.0f", options.gainDB)) dB", value: $options.gainDB, in: -30...30)

        case .fade:
            Stepper("Fade in: \(Int(options.fadeInSec)) s", value: $options.fadeInSec, in: 0...30)
            Stepper("Fade out: \(Int(options.fadeOutSec)) s", value: $options.fadeOutSec, in: 0...30)

        case .downmix:
            Picker("Channels", selection: $options.downmix) {
                ForEach(DownmixMode.allCases) { Text($0.label).tag($0) }
            }

        case .removeSilence:
            hint("Removes silence at the start and long silent gaps (below −50 dB).")

        case .gif:
            Picker("Format", selection: $options.gifFormat) {
                ForEach(GifFormat.allCases) { Text($0.label).tag($0) }
            }
            Stepper("Frames per second: \(options.gifFps)", value: $options.gifFps, in: 5...30)
            Stepper("Width: \(options.gifWidth) px", value: $options.gifWidth, in: 120...1280, step: 20)
            times

        case .posterFrame:
            TextField("Time", text: $options.posterTime, prompt: Text(verbatim: "0:01"))

        case .contactSheet:
            Stepper("Columns: \(options.sheetColumns)", value: $options.sheetColumns, in: 1...10)
            Stepper("Rows: \(options.sheetRows)", value: $options.sheetRows, in: 1...10)

        case .burnSubtitles:
            subtitleFile
            accelerationToggle
            hint("Without a file, the subtitles inside the video are used.")

        case .softSubtitles:
            subtitleFile
            hint("Adds a subtitle track that viewers can switch on. No re-encoding.")

        case .inspect:
            hint("Shows codecs, resolution, duration and tracks.")

        case .custom:
            TextField("Arguments", text: $options.customArgs, axis: .vertical)
                .font(.callout.monospaced())
            hint("Inserted between the input and the output file.")
        }
    }

    private var accelerationToggle: some View {
        Toggle("Apple hardware acceleration", isOn: $options.useHardware)
            .help("Converts with the video chip instead of the processor. Saves power; files can be a bit larger.")
    }

    private var heights: [Int] {
        Array(Set([2160, 1440, 1080, 720, 480, 360, options.resizeHeight])).sorted(by: >)
    }

    private var speeds: [Double] {
        Array(Set([0.25, 0.5, 0.75, 1.25, 1.5, 2, 3, 4, options.speedFactor])).sorted()
    }

    @ViewBuilder private var transcode: some View {
        Picker("Video codec", selection: $options.videoCodec) {
            ForEach(ConvVideoCodec.allCases) { Text($0.label).tag($0) }
        }
        if options.videoCodec.supportsHardware {
            accelerationToggle
        }
        let hardware = options.useHardware && options.videoCodec.supportsHardware
        if options.videoCodec.usesCRF && !hardware {
            Toggle("Target a fixed bitrate", isOn: $options.useBitrate)
            if options.useBitrate {
                TextField("Video bitrate", text: $options.videoBitrate, prompt: Text(verbatim: "5M"))
            } else {
                LabeledContent("Quality (CRF \(options.crf))") {
                    Slider(value: integer($options.crf), in: 14...40) {
                        Text("Quality")
                    } minimumValueLabel: {
                        Text("High")
                    } maximumValueLabel: {
                        Text("Small")
                    }
                    .labelsHidden()
                }
                if options.videoCodec == .h264 || options.videoCodec == .h265 {
                    Picker("Encoder effort", selection: $options.speedPreset) {
                        ForEach(EncoderSpeed.allCases) { Text($0.label).tag($0) }
                    }
                }
            }
        } else if options.videoCodec != .copy && options.videoCodec != .prores {
            TextField("Video bitrate", text: $options.videoBitrate, prompt: Text(verbatim: "5M"))
        }
        audio(allowCopy: true)
        Picker("Container", selection: $options.container) {
            ForEach(ConvContainer.allCases) { Text($0.label).tag($0) }
        }
    }

    @ViewBuilder private func audio(allowCopy: Bool) -> some View {
        Picker("Audio", selection: $options.audioCodec) {
            ForEach(ConvAudioCodec.allCases.filter { allowCopy || $0 != .copy }) { Text($0.label).tag($0) }
        }
        if options.audioCodec.isLossy {
            Picker("Audio bitrate", selection: $options.audioBitrate) {
                ForEach(Array(Set([96, 128, 160, 192, 256, 320, options.audioBitrate])).sorted(), id: \.self) {
                    Text("\($0) kbit/s").tag($0)
                }
            }
        }
    }

    @ViewBuilder private var times: some View {
        TextField("Start", text: $options.trimStart, prompt: Text(verbatim: "0:00"))
        TextField("End", text: $options.trimEnd, prompt: Text("End"))
    }

    private var subtitleFile: some View {
        LabeledContent("Subtitle file") {
            HStack {
                if !options.subtitleFile.isEmpty {
                    Text(URL(filePath: options.subtitleFile).lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Clear", systemImage: "xmark.circle.fill") { options.subtitleFile = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt"].compactMap { UTType(filenameExtension: $0) }
                    if panel.runModal() == .OK, let url = panel.url { options.subtitleFile = url.path }
                }
            }
        }
    }

    private func number(_ title: LocalizedStringKey, _ value: Binding<Int>) -> some View {
        TextField(title, value: value, format: .number.grouping(.never))
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func integer(_ value: Binding<Int>) -> Binding<Double> {
        Binding { Double(value.wrappedValue) } set: { value.wrappedValue = Int($0.rounded()) }
    }
}
