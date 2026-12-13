import Foundation
import Observation

/// Owns the download list (queue and history) and runs up to `maxConcurrent` jobs.
@Observable @MainActor
final class DownloadQueue {
    private(set) var jobs: [DownloadJob] = []
    private(set) var isPaused = false

    var maxConcurrent: Int {
        didSet {
            defaults.set(maxConcurrent, forKey: "Downloads.parallel")
            pump()
        }
    }

    /// Called whenever a job reaches an end state, and when the queue runs empty.
    @ObservationIgnored var onJobEnded: @MainActor (DownloadJob) -> Void = { _ in }

    @ObservationIgnored private var running: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let tools: ToolManager
    @ObservationIgnored private let historyURL: URL?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(tools: ToolManager, historyURL: URL?, defaults: UserDefaults = .standard) {
        self.tools = tools
        self.historyURL = historyURL
        self.defaults = defaults
        maxConcurrent = max(1, min(6, defaults.object(forKey: "Downloads.parallel") as? Int ?? 2))
        if let historyURL, let data = try? Data(contentsOf: historyURL),
           let records = try? JSONDecoder().decode([DownloadJob.Record].self, from: data) {
            jobs = records.map(DownloadJob.init(record:))
        }
    }

    var activeCount: Int { jobs.count { $0.state.isActive } }
    var queuedCount: Int { jobs.count { $0.state == .queued } }
    var hasWork: Bool { jobs.contains { !$0.state.isFinished } }

    /// Average progress of the running jobs, for the Dock tile.
    var overallFraction: Double? {
        let active = jobs.filter { $0.state.isActive }
        guard !active.isEmpty else { return nil }
        return active.reduce(0) { $0 + ($1.fraction ?? 0) } / Double(active.count)
    }

    // MARK: Commands

    /// Adds a download, unless the same link with the same settings is already pending.
    @discardableResult
    func add(url: String, options: DownloadOptions, title: String? = nil) -> DownloadJob? {
        add([(url, title)], options: options).first
    }

    /// Adds several links at once. They appear on top of the list and run in the
    /// order given. Returns the jobs that were actually added.
    @discardableResult
    func add(_ items: [(url: String, title: String?)], options: DownloadOptions) -> [DownloadJob] {
        var pending = Set(jobs.filter { !$0.state.isFinished && $0.options == options }.map(\.url))
        let added = items.filter { pending.insert($0.url).inserted }
            .map { DownloadJob(url: $0.url, options: options, title: $0.title) }
        guard !added.isEmpty else { return [] }
        jobs.insert(contentsOf: added, at: 0)
        save()
        pump()
        return added
    }

    func pause() {
        isPaused = true
        for job in jobs where job.state.isActive {
            stop(job)
            job.state = .queued   // resumes later; yt-dlp continues the partial file
            job.speed = 0
            job.eta = nil
        }
    }

    func resume() {
        isPaused = false
        pump()
    }

    func cancel(_ job: DownloadJob) {
        guard !job.state.isFinished else { return }
        stop(job)
        job.state = .cancelled
        ended(job)
    }

    func cancelAll() {
        for job in jobs where !job.state.isFinished {
            stop(job)
            job.state = .cancelled
        }
        save()
    }

    func retry(_ job: DownloadJob) {
        guard job.state.isFinished else { return }
        job.resetForRetry()
        save()
        pump()
    }

    /// Removes entries from the list. Downloaded files stay on disk.
    func remove(_ ids: Set<UUID>) {
        for job in jobs where ids.contains(job.id) { stop(job) }
        jobs.removeAll { ids.contains($0.id) }
        save()
        pump()
    }

    func clearFinished() {
        jobs.removeAll { $0.state.isFinished }
        save()
    }

    /// Stops all processes (app is quitting) and writes the history.
    func shutdown() {
        isPaused = true
        for job in jobs where running[job.id] != nil { stop(job) }
        saveTask?.cancel()
        write()
    }

    // MARK: Scheduling

    private func stop(_ job: DownloadJob) {
        running.removeValue(forKey: job.id)?.cancel()
    }

    private func pump() {
        guard !isPaused else { return }
        // Oldest first; within one batch from top to bottom.
        while running.count < maxConcurrent,
              let next = jobs.filter({ $0.state == .queued && running[$0.id] == nil })
                  .min(by: { $0.added < $1.added }) {
            next.state = .preparing
            running[next.id] = Task { [weak self] in await self?.run(next) }
        }
    }

    private func run(_ job: DownloadJob) async {
        let outcome: JobState
        do {
            outcome = try await perform(job)
        } catch is CancellationError {
            return   // cancel/pause/remove already set the state
        } catch {
            outcome = .failed(error.localizedDescription)
        }
        guard !Task.isCancelled else { return }
        running[job.id] = nil
        job.state = outcome
        job.speed = 0
        job.eta = nil
        ended(job)
        pump()
    }

    private func ended(_ job: DownloadJob) {
        save()
        onJobEnded(job)
        pump()
    }

    private func perform(_ job: DownloadJob) async throws -> JobState {
        let paths = await tools.readyPaths()
        try Task.checkCancellation()
        guard let ytdlp = paths.ytdlp else { throw ToolError.missing(.ytdlp) }
        guard let ffmpeg = paths.ffmpeg else { throw ToolError.missing(.ffmpeg) }

        let child = ChildProcess(executable: ytdlp,
                                 arguments: YTDLPArguments.download(url: job.url, options: job.options, tools: paths),
                                 environment: paths.environment)
        var progress = StreamProgress()
        var errors: [String] = []
        var files: [String] = []
        var archived = false, existed = false
        var lastUpdate = ContinuousClock.now - .seconds(1)

        let status = try await withTaskCancellationHandler {
            try child.start()
            for await line in child.output {
                if Task.isCancelled { break }
                switch YTDLPEvent.parse(line.text) {
                case .progress(let p):
                    guard let done = p.downloaded, let total = p.total, total > 0 else {
                        job.state = .running
                        continue
                    }
                    guard let overall = progress.update(formatID: p.formatID, fraction: done / total) else { continue }
                    // Four updates a second are plenty and keep the numbers readable.
                    guard p.finished || ContinuousClock.now - lastUpdate > .milliseconds(250) else { continue }
                    lastUpdate = .now
                    job.state = .running
                    job.fraction = overall
                    if let speed = p.speed { job.speed = job.speed == 0 ? speed : job.speed * 0.7 + speed * 0.3 }
                    job.eta = p.eta
                case .meta(let meta):
                    job.title = meta.title ?? job.title
                    job.uploader = meta.uploader
                    job.duration = meta.duration
                    job.height = meta.height
                    job.thumbnail = meta.thumbnail.flatMap(URL.init(string:))
                    progress = StreamProgress()
                    job.fraction = nil
                case .parts(let parts):
                    progress.setParts(parts)
                case .file(let path):
                    files.append(path)
                    job.outputPath = path
                case .alreadyArchived:
                    archived = true
                    job.appendLog(line.text)
                case .alreadyDownloaded:
                    existed = true
                    job.appendLog(line.text)
                case .postProcessing(let step):
                    job.state = .processing(step)
                    job.speed = 0
                    job.eta = nil
                    job.appendLog(line.text)
                case .error(let message):
                    errors.append(message)
                    job.appendLog(line.text)
                case .log(let text):
                    job.appendLog(text)
                }
            }
            return await child.wait()
        } onCancel: {
            child.terminate()
        }
        try Task.checkCancellation()

        guard status == 0 else {
            return .failed(errors.last ?? job.log.suffix(3).joined(separator: "\n"))
        }
        if files.isEmpty {
            return archived ? .skipped(String(localized: "Already in the download archive"))
                            : .failed(errors.last ?? String(localized: "Nothing was downloaded."))
        }
        if !existed {
            let runner = FFmpegRunner(ffmpeg: ffmpeg)
            for (index, path) in files.enumerated() {
                let result = try await DownloadPostProcessor.run(
                    file: URL(filePath: path), options: job.options, paths: paths, runner: runner,
                    onStage: { job.state = .processing($0); job.fraction = nil },
                    onProgress: { job.fraction = $0 },
                    onLog: { job.appendLog($0) })
                files[index] = result.path
            }
            job.outputPath = files.last
        }
        job.size = files.reduce(0) { total, path in
            total + Int64((try? URL(filePath: path).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        job.fraction = 1
        return .completed
    }

    // MARK: History

    private func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.write()
        }
    }

    private func write() {
        guard let historyURL else { return }
        let records = jobs.prefix(500).map(\.record)
        if let data = try? JSONEncoder().encode(Array(records)) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }
}
