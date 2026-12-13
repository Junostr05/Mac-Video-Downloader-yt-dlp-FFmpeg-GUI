import SwiftUI

struct DownloadInspector: View {
    @Environment(AppModel.self) private var model
    @State private var videoQuality: QualityPreset = .best
    @State private var showAdvanced = false

    var body: some View {
        @Bindable var model = model
        let options = $model.options
        let audioOnly = model.options.quality.isAudioOnly
        let custom = !model.options.customFormat.isEmpty

        Form {
            Section {
                Picker("Save as", selection: audioBinding) {
                    Text("Video").tag(false)
                    Text("Audio").tag(true)
                }
                    .help("Video with sound, or only the audio track.")
                .pickerStyle(.segmented)
                .disabled(custom)

                if audioOnly {
                    Picker("Format", selection: options.audioFormat) {
                        ForEach(AudioFormat.allCases) { Text($0.label).tag($0) }
                    }
                        .help("File type of the audio. MP3 and M4A play everywhere; FLAC and WAV don’t lose quality.")
                    if model.options.audioFormat.isLossy {
                        Picker("Bitrate", selection: options.audioBitrate) {
                            Text("Best Available").tag(Int?.none)
                            ForEach([320, 256, 192, 160, 128, 96], id: \.self) { kbps in
                                Text("\(kbps) kbit/s").tag(Int?.some(kbps))
                            }
                        }
                            .help("Higher sounds better and makes bigger files. It can’t improve on the source.")
                    }
                } else {
                    Picker("Resolution", selection: options.quality) {
                        ForEach(QualityPreset.allCases.filter { !$0.isAudioOnly }) { Text($0.label).tag($0) }
                    }
                        .help("The highest resolution to fetch. If the video has less, you get the best it has.")
                    CodecPicker(selection: options.codecPreset)
                    if model.options.wantsH264 {
                        Toggle("Apple hardware acceleration", isOn: options.useHardware)
                            .help("Converts with the video chip instead of the processor. Saves power; files can be a bit larger.")
                    }
                    Picker("Container", selection: options.container) {
                        ForEach(Container.allCases.filter { !model.options.wantsH264 || $0 != .webm }) {
                            Text($0.label).tag($0)
                        }
                    }
                        .help("The file type. Automatic picks one that fits the codec.")
                }
            } header: {
                Text("Format")
            } footer: {
                if custom {
                    Text("A custom format selector under Advanced overrides these settings.")
                }
            }

            Section("Destination") {
                FolderPicker(title: "Save to", path: options.outputDir)
            }

            Section("Subtitles") {
                Toggle("Download subtitles", isOn: options.downloadSubs)
                    .help("Fetches subtitles the creator provided. Works only if the video has them.")
                Toggle("Include automatic captions", isOn: options.autoSubs)
                    .help("Machine-made captions, mainly on YouTube. Quality varies.")
                if model.options.downloadSubs || model.options.autoSubs {
                    TextField("Languages", text: options.subLangs, prompt: Text(verbatim: "de,en"))
                        .help("Comma-separated language codes, or “all”.")
                    if !audioOnly {
                        Toggle("Embed in the video", isOn: options.embedSubs)
                            .help("Puts the subtitles into the video file instead of separate files.")
                    }
                }
            }

            Section("Extras") {
                Toggle("Title, author and date", isOn: options.embedMetadata)
                    .help("Writes these details into the file, as far as the website provides them.")
                Toggle("Cover image", isOn: options.embedThumbnail)
                    .help("Stores the preview picture inside the file. Not possible with WAV or WebM.")
                Toggle("Chapter markers", isOn: options.embedChapters)
                    .help("Keeps the chapters so you can jump between them. Only if the video has chapters.")
                Toggle("Even out loudness", isOn: options.normalizeAudio)
                    .help("Adjusts the volume to a standard level after downloading. Takes a bit longer.")
                Toggle("Remove sponsor segments", isOn: options.sponsorBlockRemove)
                    .help("Cuts out ads that viewers have marked in the SponsorBlock database. YouTube only, and only if someone has marked this video. Cuts can be a few seconds off.")
                if model.options.sponsorBlockRemove {
                    ForEach(SponsorCategory.allCases) { category in
                        Toggle(category.label, isOn: sponsorBinding(category))
                            .help("Also cut segments of this kind, where viewers have marked them.")
                            .padding(.leading, 16)
                    }
                }
            }

            Section {
                Button {
                    withAnimation { showAdvanced.toggle() }
                } label: {
                    HStack {
                        Text("Advanced")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(showAdvanced ? Text("Expanded") : Text("Collapsed"))
                if showAdvanced { advanced }
            }

            Section {
                Button("Copy yt-dlp Command") {
                    let url = model.links.first ?? "URL"
                    Pasteboard.copy(YTDLPArguments.command(url: url, options: model.options, tools: model.tools.paths))
                }
                Button("Reset Options") {
                    var fresh = DownloadOptions.default
                    fresh.outputDir = model.options.outputDir
                    model.options = fresh
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.options.codecPreset) {
            if model.options.wantsH264 && model.options.container == .webm { model.options.container = .auto }
        }
        .onAppear { if !model.options.quality.isAudioOnly { videoQuality = model.options.quality } }
    }

    @ViewBuilder private var advanced: some View {
        @Bindable var model = model
        let options = $model.options

        TextField("File name", text: options.outputTemplate)
            .help("Pattern for the file name, built from details such as title, channel or date.")
            .font(.callout.monospaced())
        Menu("File name presets") {
            Button("Title [ID]") { model.options.outputTemplate = "%(title)s [%(id)s].%(ext)s" }
            Button("Title") { model.options.outputTemplate = "%(title)s.%(ext)s" }
            Button("Channel – Title") { model.options.outputTemplate = "%(uploader)s - %(title)s.%(ext)s" }
            Button("Date – Title") { model.options.outputTemplate = "%(upload_date>%Y-%m-%d)s %(title)s.%(ext)s" }
            Button("Playlist folder / Number – Title") {
                model.options.outputTemplate = "%(playlist_title|)s/%(playlist_index&{} - |)s%(title)s.%(ext)s"
            }
        }
        TextField("Clip from", text: clipBinding(.start), prompt: Text(verbatim: "0:00"))
            .help("Download only part of the video, from this time. Empty means the start.")
        TextField("Clip to", text: clipBinding(.end), prompt: Text("End"))
            .help("End of the part to download. Empty means the end of the video.")
        Picker("Cookies", selection: options.cookieBrowser) {
            ForEach(CookieBrowser.allCases) { Text($0.label).tag($0) }
        }
            .help("Use your browser login for private, members-only or age-restricted videos.")
        Toggle("Skip videos downloaded before", isOn: options.useArchive)
            .help("Remembers downloads in the destination folder and doesn’t fetch them again.")
        Toggle("Optimize for web streaming", isOn: options.webOptimize)
            .help("Lets the file start playing in a browser right away. MP4, MOV and M4A only.")
        TextField("Speed limit", text: options.rateLimit, prompt: Text("e.g. 2M"))
            .help("Highest download speed per video, such as 2M. Empty means no limit.")
        Stepper("Parallel fragments: \(model.options.concurrentFragments)",
                value: options.concurrentFragments, in: 1...16)
            .help("Parts of one video loaded at once. More can be faster; some websites then slow you down.")
        TextField("Format selector", text: options.customFormat, prompt: Text(verbatim: "-f"))
            .help("For experts: a yt-dlp format filter. Replaces resolution and codec.")
            .font(.callout.monospaced())
        TextField("Extra arguments", text: options.extraArgs, prompt: Text(verbatim: "--proxy …"))
            .help("For experts: additional yt-dlp options.")
            .font(.callout.monospaced())
    }

    private var audioBinding: Binding<Bool> {
        Binding {
            model.options.quality.isAudioOnly
        } set: { audio in
            if audio {
                if !model.options.quality.isAudioOnly { videoQuality = model.options.quality }
                model.options.quality = .audioOnly
            } else {
                model.options.quality = videoQuality
            }
        }
    }

    private enum ClipEdge { case start, end }

    private func clipBinding(_ edge: ClipEdge) -> Binding<String> {
        Binding {
            let (start, end) = ClipRange.split(model.options.sectionRange)
            return edge == .start ? start : end
        } set: { value in
            var (start, end) = ClipRange.split(model.options.sectionRange)
            if edge == .start { start = value } else { end = value }
            model.options.sectionRange = ClipRange.join(start, end)
        }
    }

    private func sponsorBinding(_ category: SponsorCategory) -> Binding<Bool> {
        Binding {
            model.options.sponsorBlockCategories.split(separator: ",").contains(Substring(category.rawValue))
        } set: { on in
            var set = Set(model.options.sponsorBlockCategories.split(separator: ",").map(String.init))
            if on { set.insert(category.rawValue) } else { set.remove(category.rawValue) }
            model.options.sponsorBlockCategories = set.sorted().joined(separator: ",")
        }
    }
}
