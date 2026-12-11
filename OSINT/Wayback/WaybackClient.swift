import Foundation

/// One saved copy of a URL in the Internet Archive.
nonisolated struct WaybackCapture: Hashable, Sendable {
    /// The archive's 14-digit timestamp, e.g. `20230517140322`.
    let timestamp: String
    let original: URL
    let mimeType: String
    let statusCode: Int?

    var date: Date? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let digits = Array(timestamp)
        guard digits.count >= 14 else { return nil }
        func number(_ range: Range<Int>) -> Int? { Int(String(digits[range])) }
        return utc.date(from: DateComponents(
            year: number(0..<4), month: number(4..<6), day: number(6..<8),
            hour: number(8..<10), minute: number(10..<12), second: number(12..<14)
        ))
    }

    /// The saved bytes exactly as captured, without the archive's toolbar.
    var rawURL: URL? {
        URL(string: "https://web.archive.org/web/\(timestamp)id_/\(original.absoluteString)")
    }

    /// The archive's own page for this capture.
    var viewerURL: URL? {
        URL(string: "https://web.archive.org/web/\(timestamp)/\(original.absoluteString)")
    }
}

/// What the archive holds for one link.
nonisolated struct WaybackLookup: Identifiable, Sendable {
    let linkID: PostLink.ID
    let url: URL
    let captures: [WaybackCapture]
    let error: String?

    var id: PostLink.ID { linkID }
    var first: Date? { captures.compactMap(\.date).min() }
    var last: Date? { captures.compactMap(\.date).max() }
    /// The most recent capture that succeeded, the best one to recover.
    var best: WaybackCapture? {
        captures.filter { $0.statusCode == 200 }.max { $0.timestamp < $1.timestamp } ?? captures.last
    }
}

/// Looks links up in the Internet Archive's Wayback Machine through its CDX index, and recovers
/// saved copies of media that's gone.
nonisolated enum WaybackClient {
    private static let concurrency = 3

    /// Parses the CDX JSON format: an array of rows whose first row names the columns.
    static func parseCDX(_ data: Data) -> [WaybackCapture] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]], let header = rows.first else { return [] }
        func column(_ name: String) -> Int? { header.firstIndex(of: name) }
        guard let timestampColumn = column("timestamp"), let originalColumn = column("original") else { return [] }
        let mimeColumn = column("mimetype")
        let statusColumn = column("statuscode")
        return rows.dropFirst().compactMap { row in
            guard row.count > max(timestampColumn, originalColumn), let original = URL(string: row[originalColumn]) else { return nil }
            return WaybackCapture(
                timestamp: row[timestampColumn],
                original: original,
                mimeType: mimeColumn.map { row.count > $0 ? row[$0] : "" } ?? "",
                statusCode: statusColumn.flatMap { row.count > $0 ? Int(row[$0]) : nil }
            )
        }
    }

    static func captures(of url: URL) async throws -> [WaybackCapture] {
        var components = URLComponents(string: "https://web.archive.org/cdx/search/cdx")
        components?.queryItems = [
            URLQueryItem(name: "url", value: url.absoluteString),
            URLQueryItem(name: "output", value: "json"),
            URLQueryItem(name: "fl", value: "timestamp,original,mimetype,statuscode"),
            // Identical captures are collapsed, so the list shows real changes.
            URLQueryItem(name: "collapse", value: "digest"),
            URLQueryItem(name: "limit", value: "200")
        ]
        guard let requestURL = components?.url else { return [] }
        var request = URLRequest(url: requestURL)
        request.timeoutInterval = 45
        for attempt in 0..<3 {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return parseCDX(data) }
            guard status == 429 || status >= 500 else { throw ArchiveClient.Failure.badStatus(status) }
            try await Task.sleep(for: .seconds(3 << attempt))
        }
        throw ArchiveClient.Failure.unavailable
    }

    @concurrent
    static func lookUp(_ links: [PostLink], progress: @escaping @Sendable (WaybackLookup, Int, Int) async -> Void) async -> [WaybackLookup] {
        var results: [WaybackLookup] = []
        await withTaskGroup(of: WaybackLookup.self) { group in
            var pending = links.makeIterator()
            func addNext() {
                guard let link = pending.next() else { return }
                group.addTask {
                    let url = MediaHost.directURL(for: link.url)
                    do {
                        // The archive asks clients to pace themselves.
                        try await Task.sleep(for: .milliseconds(300))
                        return WaybackLookup(linkID: link.id, url: url, captures: try await captures(of: url), error: nil)
                    } catch {
                        return WaybackLookup(linkID: link.id, url: url, captures: [], error: error.localizedDescription)
                    }
                }
            }
            for _ in 0..<concurrency { addNext() }
            while let result = await group.next() {
                results.append(result)
                await progress(result, results.count, links.count)
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                addNext()
            }
        }
        return results
    }

    /// Downloads a capture into the job folder under the link's own file prefix, so the rest of
    /// the app treats it like any other download.
    static func recover(_ capture: WaybackCapture, prefix: String, into folder: URL) async throws -> URL {
        guard let raw = capture.rawURL else { throw CocoaError(.fileWriteUnknown) }
        let (temporary, response) = try await URLSession.shared.download(from: raw)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ArchiveClient.Failure.badStatus(status) }
        var name = capture.original.lastPathComponent
        if name.isEmpty || name == "/" {
            name = "page.html"
        }
        let destination = folder.appending(path: "\(prefix)_1_wayback-\(capture.timestamp)-\(name)")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}
