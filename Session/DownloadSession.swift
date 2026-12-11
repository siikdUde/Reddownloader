import Foundation
import Observation

/// Owns the loaded CSV or Reddit profile, its links, the queue of jobs after it, the chosen
/// output folder, and download progress.
@Observable
final class DownloadSession {
    /// The `UserDefaults` key for the Imgur Client ID, which is kept between launches.
    static let imgurClientIDKey = "imgurClientID"

    private(set) var table: CSVTable?
    private(set) var selectedColumn: Int?
    private(set) var analysis: LinkAnalysis?
    private(set) var profile: RedditProfile?
    /// Local AI models in Ollama, shared by Settings, summaries, and the AI Analyst.
    let ollama = OllamaModelManager()

    /// Profiles loaded this session, newest first, so they can be compared with the open one.
    private(set) var recentProfiles: [RedditProfile] = []
    private(set) var outputFolder: URL?
    var options = OptionsStore.loadOptions() {
        didSet { OptionsStore.save(options) }
    }

    /// Setting a message shows it in an alert.
    var errorMessage: String?

    /// Drives the alert. It's worked out from `errorMessage` rather than stored, because two
    /// stored properties updating each other in `didSet` recurse forever: `didSet` runs even
    /// when the value doesn't change.
    var isShowingError: Bool {
        get { errorMessage != nil }
        set {
            if !newValue {
                errorMessage = nil
            }
        }
    }

    /// Finished downloads, newest first, kept between launches.
    private(set) var finishedJobs = JobHistoryStore.load() {
        didSet { JobHistoryStore.save(finishedJobs) }
    }

    /// Whether new Reddit users are also looked up in the archive, and whether their comments are too.
    var scansArchive = OptionsStore.bool(forKey: OptionsStore.scansArchiveKey, default: true) {
        didSet { UserDefaults.standard.set(scansArchive, forKey: OptionsStore.scansArchiveKey) }
    }
    var scansComments = OptionsStore.bool(forKey: OptionsStore.scansCommentsKey, default: false) {
        didSet { UserDefaults.standard.set(scansComments, forKey: OptionsStore.scansCommentsKey) }
    }

    /// What's in the open job's saved images, for smart search and highlights.
    let smartSearch = SmartSearchIndex()

    /// Reddit users the person follows, checked for new posts in one go.
    let following = FollowingList()

    /// Checks followed users in the background on a schedule.
    let watchtower = Watchtower()

    /// Investigation cases grouping users, notes, and pinned evidence.
    let cases = CaseStore()

    /// When the current job's download began, for speed and time-remaining estimates.
    private(set) var downloadStartedAt: Date?

    /// The post shown in the inspector panel beside the posts, if any.
    var inspectedLinkID: PostLink.ID?

    /// What the main window shows beside the sidebar.
    var destination = AppDestination.home {
        didSet {
            if case .tool(let panel) = destination {
                recentTools.removeAll { $0 == panel }
                recentTools.insert(panel, at: 0)
                recentTools = Array(recentTools.prefix(Self.recentToolLimit))
                UserDefaults.standard.set(recentTools.map(\.rawValue), forKey: Self.recentToolsKey)
            }
        }
    }

    /// The tool being shown, if any. Setting `nil` goes back to the open job.
    var activePanel: ToolPanel? {
        get {
            if case .tool(let panel) = destination { panel } else { nil }
        }
        set {
            destination = newValue.map(AppDestination.tool) ?? .home
        }
    }

    /// Tools opened lately, most recent first, for the sidebar and the tool library.
    private(set) var recentTools: [ToolPanel] = (UserDefaults.standard.stringArray(forKey: DownloadSession.recentToolsKey) ?? [])
        .compactMap(ToolPanel.init(rawValue:))

    private static let recentToolsKey = "recentTools"
    private static let recentToolLimit = 6

    /// What changed on each profile since it was last opened, by lowercased username.
    private(set) var changeReports: [String: ProfileChangeReport] = [:]

    /// The open profile's changes since last time, once worked out.
    var currentChangeReport: ProfileChangeReport? {
        profile.flatMap { changeReports[$0.username.lowercased()] }
    }

    /// Whether a panel has what it needs: a profile, or a job whose files can be looked at.
    func canOpen(_ panel: ToolPanel) -> Bool {
        switch panel.requirement {
        case .profile: profile != nil
        case .files: hasJob && jobFolder != nil
        case .none: true
        }
    }

    /// The saved file shown in Quick Look, and the files that can be paged through beside it.
    var previewedFile: URL?
    private(set) var previewFiles: [URL] = []

    /// Jobs that start one after another once the current one finishes downloading.
    private(set) var queue: [QueuedJob] = []

    /// The job being loaded or open right now, so the same user isn't queued twice.
    private(set) var currentJob: QueuedJob?

    private(set) var isLoading = false
    /// Describes what's being loaded, e.g. how many profile posts have been found.
    private(set) var loadingMessage: String?
    /// The stages and live count of the current load, for the loading screen.
    private(set) var loadingProgress: LoadingProgress?
    private(set) var isLoadingProfile = false
    private(set) var isRunning = false
    private(set) var hasStarted = false
    private(set) var completedCount = 0
    /// How many links the current download includes.
    private(set) var queuedCount = 0
    private(set) var imagesSaved = 0
    private(set) var bytesSaved: Int64 = 0
    private(set) var statuses: [PostLink.ID: LinkStatus] = [:]

    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    #if os(iOS)
    /// Keeps downloads running, with a Live Activity, after the user leaves the app.
    @ObservationIgnored private let backgroundActivity = BackgroundDownloadActivity()
    #endif

    init() {
        // Watchtower reads the followed list each time it runs, so changes are picked up.
        defer {
            watchtower.start { [weak self] in self?.following.users.map(\.username) ?? [] }
        }
        if let folder = OutputFolderStore.load() {
            _ = folder.startAccessingSecurityScopedResource()
            outputFolder = folder
        } else {
            #if os(iOS)
            // iOS has no Finder, so files go into the app's own folder, which the Files app shows.
            outputFolder = .documentsDirectory
            #endif
        }

        #if os(iOS)
        backgroundActivity.onExpiration = { [weak self] in
            self?.cancel()
        }
        #endif
    }

    /// Whether files go into the app's own Documents folder rather than one the user chose.
    var usesAppFolder: Bool {
        outputFolder?.standardizedFileURL == URL.documentsDirectory.standardizedFileURL
    }

    /// A short name for where files are saved.
    var outputFolderName: String? {
        guard let outputFolder else { return nil }
        return usesAppFolder ? String(localized: "App Folder") : outputFolder.lastPathComponent
    }

    /// The links to download, from the profile or the CSV's link column.
    var links: [PostLink] {
        profile?.links ?? analysis?.links ?? []
    }

    /// Each CSV or Reddit user gets its own folder inside the output folder.
    var jobFolder: URL? {
        guard let outputFolder else { return nil }
        if let profile {
            return outputFolder.appending(path: FolderNaming.profileFolderName(for: profile.username, style: options.profileFolderStyle), directoryHint: .isDirectory)
        }
        guard let table else { return nil }
        return outputFolder.appending(path: FolderNaming.sanitize(table.baseName), directoryHint: .isDirectory)
    }

    /// The CSV column holding the links; changing it analyzes the column again.
    var linkColumn: Int? {
        get { selectedColumn }
        set { Task { await selectColumn(newValue) } }
    }

    /// Whether a CSV or Reddit user is open.
    var hasJob: Bool {
        table != nil || profile != nil
    }

    /// The open job's name, e.g. `u/name` or `posts.csv`.
    var jobTitle: String {
        if let profile {
            return "u/\(profile.username)"
        }
        return table?.fileName ?? ""
    }

    var canStart: Bool {
        !isRunning && !isLoading && links.contains(where: isIncluded)
    }

    /// Whether some included links failed or were stopped and could be tried again.
    var canRetry: Bool {
        !isRunning && !isLoading && hasStarted && links.contains { isIncluded($0) && status(for: $0.id).isRetryable }
    }

    func status(for id: PostLink.ID) -> LinkStatus {
        statuses[id] ?? .pending
    }

    /// The status to show, which reflects the current filters for links that haven't started.
    func displayStatus(for link: PostLink) -> LinkStatus {
        statuses[link.id] ?? (isIncluded(link) ? .pending : .excluded)
    }

    /// Whether a link is part of the download. Reddit posts can be left out by visibility, type,
    /// date, and subreddit.
    func isIncluded(_ link: PostLink) -> Bool {
        guard let post = link.redditPost else { return true }

        if !options.includeHiddenPosts, post.kind == .post, post.visibility != .visible {
            return false
        }
        if !options.includeVideos, post.isVideo {
            return false
        }
        if options.limitsDates, let created = post.created {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: options.startDate)
            // The end date counts in full.
            let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: options.endDate)) ?? options.endDate
            if created < start || created >= end {
                return false
            }
        }
        if !options.subreddits.isEmpty, !options.subreddits.contains(post.subreddit) {
            return false
        }
        return true
    }

    // MARK: - Opening jobs

    /// Opens the first CSV now and queues the rest.
    func openCSVs(_ urls: [URL]) {
        // Opening something always shows it, even from inside a tool.
        destination = .home
        enqueue(urls.map { QueuedJob(source: .csv($0)) })
    }

    /// Opens a Reddit user now and queues any others. `input` may hold several usernames
    /// separated by spaces, commas, or new lines. With `startsWhenReady`, downloading starts as
    /// soon as the first user is loaded, e.g. when run from Shortcuts.
    func openProfiles(_ input: String, startsWhenReady: Bool = false) {
        let entries = input.split { $0.isWhitespace || $0 == "," || $0 == ";" }.map(String.init)
        let usernames = entries.compactMap(RedditProfileReader.username(from:))
        let invalid = entries.filter { RedditProfileReader.username(from: $0) == nil }

        if !invalid.isEmpty {
            errorMessage = String(localized: "These aren’t Reddit usernames: \(invalid.formatted(.list(type: .and))).")
        }

        let comments = scansArchive && scansComments
        if !usernames.isEmpty {
            destination = .home
        }
        enqueue(
            usernames.map { QueuedJob(source: .reddit(username: $0, scansArchive: scansArchive, scansComments: comments)) },
            startsWhenReady: startsWhenReady
        )
    }

    /// Adds the archive's deleted, removed, and hidden posts, and optionally comment images, to the open profile.
    func scanProfileArchive() {
        guard let profile, !isRunning, !isLoading else { return }
        let livePosts = profile.livePosts
        let comments = scansComments
        isLoading = true
        loadTask = Task {
            _ = await loadProfile(username: profile.username, knownPosts: livePosts, scansArchive: true, scansComments: comments)
            loadTask = nil
        }
    }

    func removeFromQueue(_ job: QueuedJob) {
        queue.removeAll { $0.id == job.id }
    }

    /// Whether a queued job can be opened straight away, skipping the ones ahead of it.
    var canOpenQueuedJob: Bool {
        !isRunning && !isLoading
    }

    /// Opens a queued job now, in place of the open one.
    func openQueuedJob(_ job: QueuedJob) {
        guard canOpenQueuedJob else { return }
        queue.removeAll { $0.id == job.id }
        isLoading = true
        loadTask = Task {
            await openNext(job, startsWhenReady: false)
        }
    }

    /// Downloads the open job and then everything in Up Next, opening the first queued job if
    /// nothing is open.
    func startQueue() {
        if canStart {
            startIfFolderChosen()
        } else if !isRunning, !isLoading, !queue.isEmpty {
            let next = queue.removeFirst()
            isLoading = true
            loadTask = Task {
                await openNext(next, startsWhenReady: true)
            }
        }
    }

    func clearQueue() {
        queue.removeAll()
    }

    func selectColumn(_ column: Int?) async {
        selectedColumn = column
        resetProgress()

        guard let table, let column else {
            analysis = nil
            return
        }

        let result = await LinkAnalysis.analyze(table, column: column)

        // Ignore stale results if the column changed while analyzing.
        if selectedColumn == column {
            analysis = result
        }
    }

    /// Opens the first job right away when nothing is busy; everything else waits in the queue.
    /// Jobs already queued or open are skipped, so adding a user twice doesn't load them twice.
    private func enqueue(_ jobs: [QueuedJob], startsWhenReady: Bool = false) {
        var seen = Set(queue.map(\.key))
        // The open job can be added again to refresh it, but not while it's still loading or downloading.
        if let currentJob, isLoading || isRunning {
            seen.insert(currentJob.key)
        }
        let fresh = jobs.filter { seen.insert($0.key).inserted }
        guard let first = fresh.first else { return }

        if isRunning || isLoading {
            queue += fresh
            return
        }

        queue += fresh.dropFirst()
        // Marked now rather than when the task starts, so the window never shows a stale idle state.
        isLoading = true
        loadTask = Task {
            await openNext(first, startsWhenReady: startsWhenReady)
        }
    }

    /// Loads `job`, moving on through the queue if it fails, e.g. for a missing account. Once one
    /// loads, starts downloading when asked to, or when more jobs are waiting and the queue is set
    /// to run automatically; the download then works through the rest of the queue.
    private func openNext(_ job: QueuedJob, startsWhenReady: Bool) async {
        var job = job
        while true {
            let loaded = await load(job)
            if Task.isCancelled {
                break
            }
            if !loaded {
                currentJob = nil
            }
            if loaded {
                loadTask = nil
                if startsWhenReady || (options.processesQueueAutomatically && !queue.isEmpty) {
                    startIfFolderChosen()
                }
                return
            }
            guard !queue.isEmpty else { break }
            job = queue.removeFirst()
        }
        loadTask = nil
    }

    private func startIfFolderChosen() {
        guard outputFolder != nil else {
            errorMessage = String(localized: "Choose where to save files, then press Download.")
            return
        }
        start()
    }

    /// Loads a job's links, returning whether it worked.
    private func load(_ job: QueuedJob) async -> Bool {
        currentJob = job
        switch job.source {
        case .csv(let url):
            return await loadCSV(at: url)
        case .reddit(let username, let scansArchive, let scansComments):
            return await loadProfile(username: username, knownPosts: nil, scansArchive: scansArchive, scansComments: scansComments)
        }
    }

    private func loadCSV(at url: URL) async -> Bool {
        isLoading = true
        loadingMessage = String(localized: "Reading \(url.lastPathComponent)…")
        loadingProgress = LoadingProgress(subject: url.lastPathComponent, stages: [.file])
        defer {
            isLoading = false
            loadingMessage = nil
            loadingProgress = nil
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let table = try await CSVTable.load(from: url)
            smartSearch.reset()
            self.table = table
            profile = nil
            await selectColumn(table.defaultLinkColumn)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Reads the user's profile, unless `knownPosts` are given, then merges in archived posts and comments.
    private func loadProfile(
        username: String,
        knownPosts: [RedditProfileReader.Post]?,
        scansArchive: Bool,
        scansComments: Bool
    ) async -> Bool {
        isLoading = true
        isLoadingProfile = true
        loadingMessage = String(localized: "Finding u/\(username)…")
        var stages: [LoadingStage] = knownPosts == nil ? [.profile] : []
        if scansArchive {
            stages.append(.archivePosts)
            if scansComments {
                stages.append(.archiveComments)
            }
        }
        loadingProgress = LoadingProgress(subject: "u/\(username)", stages: stages)
        defer {
            isLoading = false
            isLoadingProfile = false
            loadingMessage = nil
            loadingProgress = nil
        }

        do {
            var livePosts = knownPosts ?? []
            var accountProblem: (any Error)?

            if knownPosts == nil {
                do {
                    livePosts = try await RedditProfileReader().posts(forUser: username) { count in
                        self.loadingMessage = String(localized: "Reading u/\(username)’s profile… \(count) posts found")
                        self.loadingProgress?.count = count
                    }
                } catch let error as DownloadError where scansArchive {
                    // A deleted or suspended account can still have posts in the archive.
                    accountProblem = error
                }
            }

            var archivedPosts: [RedditArchive.Post]?
            var archivedComments: [RedditArchive.Post]?
            if scansArchive {
                loadingMessage = String(localized: "Searching the archive for deleted and hidden posts…")
                loadingProgress?.begin(.archivePosts)
                archivedPosts = try await RedditArchive().mediaPosts(forUser: username) { count in
                    self.loadingMessage = String(localized: "Searching the archive for deleted and hidden posts… \(count) posts checked")
                    self.loadingProgress?.count = count
                }
                if scansComments {
                    loadingMessage = String(localized: "Searching the archive for images in comments…")
                    loadingProgress?.begin(.archiveComments)
                    archivedComments = try await RedditArchive().mediaComments(forUser: username) { count in
                        self.loadingMessage = String(localized: "Searching the archive for images in comments… \(count) comments checked")
                        self.loadingProgress?.count = count
                    }
                }
                if let accountProblem, (archivedPosts?.isEmpty ?? true) && (archivedComments?.isEmpty ?? true) {
                    throw accountProblem
                }
            }

            let profile = RedditProfile(
                username: username,
                livePosts: livePosts,
                archivedPosts: archivedPosts,
                archivedComments: archivedComments,
                accountNote: accountProblem?.localizedDescription
            )
            smartSearch.reset()
            table = nil
            selectedColumn = nil
            analysis = nil
            self.profile = profile
            changeReports[profile.username.lowercased()] = await SnapshotStore.record(profile)
            recentProfiles.removeAll { $0.username.lowercased() == profile.username.lowercased() }
            recentProfiles.insert(profile, at: 0)
            if recentProfiles.count > 12 {
                recentProfiles.removeLast()
            }
            // Filters from another user's subreddits would hide everything.
            options.subreddits = options.subreddits.intersection(profile.subreddits)
            resetProgress()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = String(localized: "u/\(username): \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Downloading

    func setOutputFolder(_ url: URL) {
        outputFolder?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        outputFolder = url
        OutputFolderStore.save(url)
    }

    #if os(iOS)
    /// Goes back to saving into the app's own folder in the Files app.
    func useAppFolder() {
        outputFolder?.stopAccessingSecurityScopedResource()
        outputFolder = .documentsDirectory
        OutputFolderStore.save(nil)
    }
    #endif

    /// Downloads the open job, then each queued job in turn.
    func start() {
        guard canStart else { return }
        isRunning = true
        beginRun()
        let firstFinished = finishedJobs.first?.id

        runTask = Task {
            await download(links.filter(isIncluded), keepingStatuses: false)

            while !Task.isCancelled, !queue.isEmpty {
                let job = queue.removeFirst()
                updateBackgroundActivity(loading: job.title)
                guard await load(job), !Task.isCancelled else { continue }
                if links.contains(where: isIncluded) {
                    await download(links.filter(isIncluded), keepingStatuses: false)
                }
            }

            await endRun(since: firstFinished)
        }
    }

    /// Downloads the links that failed or were stopped again, keeping everyone else's results.
    func retryFailed() {
        guard canRetry else { return }
        isRunning = true
        beginRun()
        let firstFinished = finishedJobs.first?.id
        let retrying = links.filter { isIncluded($0) && status(for: $0.id).isRetryable }

        runTask = Task {
            await download(retrying, keepingStatuses: true)
            await endRun(since: firstFinished)
        }
    }

    /// Asks for notification permission and, on iOS, permission to keep running in the background.
    /// Called straight from the user's tap, which the background task requires.
    private func beginRun() {
        if options.notifiesWhenFinished {
            Task {
                await DownloadNotifier.requestAuthorization()
            }
        }
        #if os(iOS)
        backgroundActivity.begin(title: String(localized: "Downloading \(jobTitle)"), subtitle: String(localized: "Starting…"))
        #endif
    }

    /// Tells the user what finished. `previousNewest` is the newest finished job before this run.
    private func endRun(since previousNewest: FinishedJob.ID?) async {
        let wasCancelled = Task.isCancelled
        isRunning = false
        runTask = nil
        #if os(iOS)
        backgroundActivity.end(success: !wasCancelled)
        #endif

        #if os(macOS)
        if !wasCancelled, options.revealsWhenFinished {
            revealJobFolder()
        }
        #endif

        guard !wasCancelled, options.notifiesWhenFinished else { return }
        let newJobs = Array(finishedJobs.prefix { $0.id != previousNewest })
        await DownloadNotifier.notifyFinished(jobs: newJobs)
    }

    private func updateBackgroundActivity(loading title: String? = nil) {
        #if os(iOS)
        let subtitle = if let title {
            String(localized: "Loading \(title)…")
        } else {
            String(localized: "\(completedCount) of \(queuedCount) posts · \(imagesSaved) files")
        }
        backgroundActivity.update(
            title: String(localized: "Downloading \(title ?? jobTitle)"),
            subtitle: subtitle,
            completed: completedCount,
            total: queuedCount
        )
        #endif
    }

    private func download(_ selected: [PostLink], keepingStatuses: Bool) async {
        guard let jobFolder else { return }
        do {
            try FileManager.default.createDirectory(at: jobFolder, withIntermediateDirectories: true)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let links = self.links
        if !keepingStatuses {
            statuses = [:]
            for link in links where !isIncluded(link) {
                statuses[link.id] = .excluded
            }
        }
        for link in selected {
            statuses[link.id] = .pending
        }
        completedCount = 0
        imagesSaved = 0
        bytesSaved = 0
        queuedCount = selected.count
        hasStarted = true
        downloadStartedAt = .now

        var options = options
        options.imgurClientID = UserDefaults.standard.string(forKey: Self.imgurClientIDKey) ?? ""
        let downloader = ImageDownloader(jobFolder: jobFolder, options: options)
        RedditPageReader.shared.pagesAtOnce = options.redditPagesAtOnce
        let limit = options.concurrentPosts
        var savedFiles: [URL] = []
        updateBackgroundActivity()

        await withTaskGroup(of: LinkResult.self) { group in
            var pending = selected.makeIterator()

            // Keep at most `limit` posts in flight, starting the next as each finishes.
            for _ in 0..<limit {
                guard let link = pending.next() else { break }
                statuses[link.id] = .working
                group.addTask { await downloader.process(link) }
            }

            while let result = await group.next() {
                record(result)
                savedFiles += result.savedFiles

                if !Task.isCancelled, let link = pending.next() {
                    statuses[link.id] = .working
                    group.addTask { await downloader.process(link) }
                }
            }
        }

        for link in selected where status(for: link.id) == .pending {
            statuses[link.id] = .cancelled
        }

        let failedCount = selected.count { status(for: $0.id).isRetryable }
        finishedJobs.insert(
            FinishedJob(
                title: jobTitle,
                isReddit: profile != nil,
                folder: jobFolder,
                filesSaved: imagesSaved,
                bytesSaved: bytesSaved,
                failedCount: failedCount,
                date: .now
            ),
            at: 0
        )
        if let profile {
            following.recordCheck(of: profile.username, newFiles: imagesSaved)
        }

        do {
            try ManifestWriter.write(links: links, statuses: statuses, to: jobFolder)
        } catch {
            errorMessage = "The files were saved, but the manifest couldn’t be written: \(error.localizedDescription)"
        }

        if options.savesReport, let profile {
            do {
                try ProfileReportWriter.write(profile: profile, to: jobFolder)
            } catch {
                errorMessage = String(localized: "The files were saved, but the profile report couldn’t be written: \(error.localizedDescription)")
            }
        }

        // Last, so the manifest and report are fingerprinted too.
        if options.writesHashes, !Task.isCancelled {
            do {
                _ = try await EvidenceHasher.write(for: jobFolder)
            } catch is CancellationError {
            } catch {
                errorMessage = String(localized: "The files were saved, but their SHA-256 list couldn’t be written: \(error.localizedDescription)")
            }
        }

        #if os(iOS)
        if options.savesToPhotos, !savedFiles.isEmpty {
            updateBackgroundActivity(loading: String(localized: "Photos"))
            let added = await PhotoLibrarySaver.add(savedFiles)
            if added < savedFiles.count {
                errorMessage = String(localized: "\(savedFiles.count - added) files couldn’t be added to Photos. They’re still in the job’s folder.")
            }
        }
        #endif

        if options.analyzesMedia, !Task.isCancelled {
            analyzeSavedMedia()
        }
    }

    func cancel() {
        runTask?.cancel()
        loadTask?.cancel()
    }

    // MARK: - Saved files

    /// Writes the open profile's report into its folder now and shows it, returning whether it worked.
    @discardableResult
    func saveProfileReport() -> Bool {
        guard let profile, let jobFolder else {
            errorMessage = String(localized: "Choose where to save files first, then save the report.")
            return false
        }
        do {
            let file = try ProfileReportWriter.write(profile: profile, to: jobFolder)
            FileRevealer.reveal([file])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func revealJobFolder() {
        guard let jobFolder else { return }
        reveal(jobFolder, fallback: outputFolder)
    }

    /// The files saved for a link in the job folder, in the order they were posted.
    func savedFiles(for link: PostLink) -> [URL] {
        guard let jobFolder else { return [] }
        let prefix = FolderNaming.filePrefix(for: link) + "_"
        let files = (try? FileManager.default.contentsOfDirectory(at: jobFolder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Whether a link has finished with files that can be previewed or shared.
    func hasSavedFiles(_ link: PostLink) -> Bool {
        if case .finished(let saved, let existing, _, _, _) = status(for: link.id) {
            return saved + existing > 0
        }
        return false
    }

    /// Selects the link's files in Finder or Files, or shows the job folder if none were saved.
    func reveal(_ link: PostLink) {
        guard let jobFolder else { return }
        let matches = savedFiles(for: link)

        if matches.isEmpty {
            reveal(jobFolder, fallback: outputFolder)
        } else {
            FileRevealer.reveal(matches)
        }
    }

    /// Shows a finished job's folder in Finder or Files.
    func reveal(_ job: FinishedJob) {
        reveal(job.currentFolder, fallback: outputFolder)
    }

    /// Opens the link's saved files in Quick Look, returning `false` when there are none.
    @discardableResult
    func preview(_ link: PostLink) -> Bool {
        let files = savedFiles(for: link)
        guard let first = files.first else { return false }
        previewFiles = files
        previewedFile = first
        return true
    }

    /// Opens one of a post's saved files in Quick Look, with its siblings to page through.
    func preview(_ file: URL, among files: [URL]) {
        previewFiles = files
        previewedFile = file
    }

    private func reveal(_ url: URL, fallback: URL?) {
        let target = FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : fallback
        if let target {
            FileRevealer.reveal([target])
        }
    }

    /// Every link's saved files, found with one directory listing rather than one per link.
    func savedFilesByLink() -> [PostLink.ID: [URL]] {
        guard let jobFolder else { return [:] }
        let files = (try? FileManager.default.contentsOfDirectory(at: jobFolder, includingPropertiesForKeys: nil)) ?? []

        var linkByPrefix: [String: PostLink.ID] = [:]
        for link in links {
            linkByPrefix[FolderNaming.filePrefix(for: link)] = link.id
        }

        // File names are `<prefix>_<number>_<name>`, and prefixes may themselves contain
        // underscores, so each underscore is tried as the end of the prefix.
        var result: [PostLink.ID: [URL]] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = file.lastPathComponent
            for index in name.indices where name[index] == "_" {
                if let id = linkByPrefix[String(name[..<index])] {
                    result[id, default: []].append(file)
                    break
                }
            }
        }
        return result
    }

    // MARK: - Smart search

    /// Runs image analysis over everything saved for the open job, including earlier downloads.
    func analyzeSavedMedia() {
        smartSearch.analyze(savedFilesByLink())
    }

    // MARK: - Following

    /// Downloads new posts from every followed user, one after another.
    func checkFollowedUsers() {
        let usernames = following.users.map(\.username)
        guard !usernames.isEmpty else { return }
        openProfiles(usernames.joined(separator: " "), startsWhenReady: true)
    }

    // MARK: - History

    func removeFinishedJobs(at offsets: IndexSet) {
        finishedJobs = finishedJobs.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    func clearHistory() {
        finishedJobs.removeAll()
    }

    private func record(_ result: LinkResult) {
        statuses[result.linkID] = result.status
        completedCount += 1
        imagesSaved += result.imagesSaved
        bytesSaved += result.bytesSaved
        updateBackgroundActivity()
    }

    private func resetProgress() {
        statuses = [:]
        completedCount = 0
        queuedCount = 0
        imagesSaved = 0
        bytesSaved = 0
        hasStarted = false
    }
}
