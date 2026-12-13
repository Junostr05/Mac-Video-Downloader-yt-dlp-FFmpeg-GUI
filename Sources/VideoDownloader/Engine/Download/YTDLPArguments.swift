import Foundation

/// Turns `DownloadOptions` + a URL into yt-dlp arguments. Pure and testable: the
/// same builder feeds the live download and "copy command".
enum YTDLPArguments {
    static let progressTag = "[[DLP]]"
    static let metaTag = "[[META]]"
    static let partsTag = "[[PARTS]]"
    static let fileTag = "[[FILE]]"

    static func download(url: String, options o: DownloadOptions, tools: ToolPaths) -> [String] {
        var a = base(tools: tools)
        a += ["--newline", "--color", "never", "--no-quiet", "--progress"]
        a += ["--progress-template",
              "download:\(progressTag)%(progress.status)s|%(progress.downloaded_bytes)s|%(progress.total_bytes,progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s|%(info.format_id)s"]
        a += ["--print", "before_dl:\(metaTag)%(.{title,uploader,duration,thumbnail,height,format_id})j"]
        a += ["--print", "before_dl:\(partsTag)%(requested_formats.:.{format_id,filesize,filesize_approx,tbr})j"]
        a += ["--print", "after_move:\(fileTag)%(filepath)s"]
        if let ffmpeg = tools.ffmpeg {
            a += ["--ffmpeg-location", ffmpeg.deletingLastPathComponent().path]
        }

        let audioOnly = o.customFormat.isEmpty && o.quality.isAudioOnly
        let webm = o.container == .webm
        if !o.customFormat.isEmpty {
            a += ["-f", o.customFormat]
        } else if audioOnly {
            a += ["-f", "bestaudio/best", "-x", "--audio-format", o.audioFormat.rawValue]
            if let kbps = o.audioBitrate, o.audioFormat.isLossy { a += ["--audio-quality", "\(kbps)K"] }
        } else {
            a += ["-f", formatSelector(o)]
            switch o.container {
            case .auto:
                if o.codecPreset == .mostCompatible || o.codecPreset == .forceH264 {
                    a += ["--merge-output-format", "mp4"]
                } else if o.embedThumbnail {
                    // WebM cannot carry cover art; MKV holds the same codecs.
                    a += ["--merge-output-format", "mkv", "--remux-video", "webm>mkv"]
                }
            case .mp4, .mov, .mkv, .webm:
                a += ["--merge-output-format", o.container.rawValue,
                      "--remux-video", o.container.rawValue]
            }
        }

        if o.downloadSubs || o.autoSubs {
            if o.downloadSubs { a += ["--write-subs"] }
            if o.autoSubs { a += ["--write-auto-subs"] }
            a += ["--sub-langs", o.subLangs.isEmpty ? "all" : o.subLangs]
            if o.embedSubs && !audioOnly { a += ["--embed-subs"] }
        }

        if o.embedMetadata { a += ["--embed-metadata"] }
        // Formats without cover art support would fail the whole job.
        let noCoverArt = audioOnly ? o.audioFormat == .wav : webm
        if o.embedThumbnail && !noCoverArt { a += ["--embed-thumbnail"] }
        if o.embedChapters { a += ["--embed-chapters"] }

        if o.sponsorBlockRemove && !o.sponsorBlockCategories.isEmpty {
            a += ["--sponsorblock-remove", o.sponsorBlockCategories]
        }
        if !o.sectionRange.isEmpty {
            a += ["--download-sections", o.sectionRange, "--force-keyframes-at-cuts"]
        }

        // `-P` keeps a "%" in the folder name from being read as a template field.
        a += ["-P", o.expandedOutputDir, "-o", o.outputTemplate]
        if o.useArchive {
            a += ["--download-archive", o.expandedOutputDir + "/.download-archive.txt"]
        }

        a += ["-N", "\(max(1, o.concurrentFragments))", "--continue"]
        if !o.rateLimit.isEmpty { a += ["--limit-rate", o.rateLimit] }
        a += cookies(o)
        a += CommandLineText.split(o.extraArgs)
        if isVideoInsidePlaylist(url) { a += ["--no-playlist"] }
        a += ["--", url]
        return a
    }

    /// Metadata only (`-J`); playlists are listed without visiting every video.
    static func probe(url: String, options o: DownloadOptions, tools: ToolPaths) -> [String] {
        var a = base(tools: tools)
        a += ["-J", "--flat-playlist", "--no-warnings"]
        a += cookies(o)
        if isVideoInsidePlaylist(url) { a += ["--no-playlist"] }
        a += ["--", url]
        return a
    }

    static func command(url: String, options: DownloadOptions, tools: ToolPaths) -> String {
        "yt-dlp " + CommandLineText.join(download(url: url, options: options, tools: tools))
    }

    private static func base(tools: ToolPaths) -> [String] {
        var a = ["--ignore-config", "--encoding", "utf-8"]
        if let deno = tools.deno { a += ["--js-runtimes", "deno:\(deno.path)"] }
        return a
    }

    private static func cookies(_ o: DownloadOptions) -> [String] {
        o.cookieBrowser == .none ? [] : ["--cookies-from-browser", o.cookieBrowser.rawValue]
    }

    /// `watch?v=…&list=…` means "this video", not the whole playlist.
    static func isVideoInsidePlaylist(_ url: String) -> Bool {
        let u = url.lowercased()
        return u.contains("list=") && (u.contains("watch?") || u.contains("youtu.be/"))
    }

    private static func formatSelector(_ o: DownloadOptions) -> String {
        let cap = o.quality.heightCap.map { "[height<=\($0)]" } ?? ""
        // WebM only holds VP9/AV1 + Opus/Vorbis.
        if o.container == .webm {
            return "bestvideo[ext=webm]\(cap)+bestaudio[ext=webm]/best[ext=webm]\(cap)/bestvideo\(cap)+bestaudio/best"
        }
        switch o.codecPreset {
        case .mostCompatible, .forceH264:
            return [
                "bestvideo[vcodec^=avc1]\(cap)+bestaudio[acodec^=mp4a]",
                "bestvideo[ext=mp4]\(cap)+bestaudio[ext=m4a]",
                "best[ext=mp4]\(cap)", "bestvideo\(cap)+bestaudio", "best\(cap)", "best",
            ].joined(separator: "/")
        case .smaller:
            return [
                "bestvideo[vcodec^=av01]\(cap)+bestaudio", "bestvideo[vcodec^=vp9]\(cap)+bestaudio",
                "bestvideo\(cap)+bestaudio", "best\(cap)", "best",
            ].joined(separator: "/")
        case .bestQuality:
            return "bestvideo\(cap)+bestaudio/best\(cap)/best"
        }
    }
}
