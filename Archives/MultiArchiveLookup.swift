import Foundation

/// What every chosen web archive holds for one link.
nonisolated struct LinkArchiveResult: Identifiable, Sendable {
    let linkID: PostLink.ID
    let url: URL
    var captures: [ArchiveCapture] = []
    var failures: [WebArchive: String] = [:]
    var checked: Set<WebArchive> = []

    var id: PostLink.ID { linkID }

    func count(in archive: WebArchive) -> Int {
        captures.count { $0.archive == archive }
    }

    var first: Date? { captures.compactMap(\.date).min() }
    var last: Date? { captures.compactMap(\.date).max() }

    /// The copy most likely to recover the original: the newest successful Wayback capture,
    /// then the newest recoverable copy from any other archive.
    var best: ArchiveCapture? {
        let recoverable = captures.filter { $0.archive.canRecover && $0.rawURL != nil && ($0.statusCode ?? 200) == 200 }
        return recoverable.filter { $0.archive == .wayback }.max { $0.timestamp < $1.timestamp }
            ?? recoverable.max { $0.timestamp < $1.timestamp }
    }

    /// For aggregated results, how many copies each holding archive has.
    var holders: [(name: String, count: Int)] {
        Dictionary(grouping: captures.compactMap(\.holder), by: { $0 })
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }
}

/// Searches several web archives for many links, a few links at a time and one archive at a
/// time per link, so no free service gets a burst of requests.
nonisolated enum MultiArchiveLookup {
    private static let concurrency = 3

    @concurrent
    static func lookUp(_ links: [PostLink], in archives: [WebArchive], progress: @escaping @Sendable (LinkArchiveResult, Int, Int) async -> Void) async {
        await withTaskGroup(of: LinkArchiveResult.self) { group in
            var pending = links.makeIterator()
            var done = 0
            func addNext() {
                guard let link = pending.next() else { return }
                group.addTask {
                    let url = MediaHost.directURL(for: link.url)
                    var result = LinkArchiveResult(linkID: link.id, url: url)
                    for archive in archives {
                        if Task.isCancelled { break }
                        do {
                            result.captures += try await WebArchiveClient.captures(of: url, in: archive)
                        } catch {
                            result.failures[archive] = error.localizedDescription
                        }
                        result.checked.insert(archive)
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                    return result
                }
            }
            for _ in 0..<concurrency { addNext() }
            while let result = await group.next() {
                done += 1
                await progress(result, done, links.count)
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                addNext()
            }
        }
    }

    /// Downloads a copy into the job folder under the link's own file prefix, so the rest of the
    /// app treats it like any other download.
    static func recover(_ capture: ArchiveCapture, prefix: String, into folder: URL) async throws -> URL {
        guard let raw = capture.rawURL else { throw WebArchiveClient.Failure.unavailable(capture.archive.title) }
        let (temporary, response) = try await URLSession.shared.download(from: raw)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ArchiveClient.Failure.badStatus(status) }
        var name = capture.original.lastPathComponent
        if name.isEmpty || name == "/" { name = "page.html" }
        let tag = capture.archive == .memento ? (capture.holder ?? "archive") : capture.archive.rawValue
        let destination = folder.appending(path: "\(prefix)_1_\(FolderNaming.sanitize(tag, maxLength: 20))-\(capture.timestamp)-\(name)")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}
