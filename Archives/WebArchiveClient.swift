import Foundation

/// Looks addresses up in several web archives. Wayback, Arquivo.pt, and Common Crawl answer in
/// CDX form; the UK Web Archive and the Memento aggregator answer with Memento link-format
/// timemaps. Two parsers cover all five.
nonisolated enum WebArchiveClient {
    enum Failure: LocalizedError {
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let name): String(localized: "\(name) didn’t answer. It may be busy or blocked on this network.")
            }
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.httpAdditionalHeaders = ["User-Agent": "Reddownloader/1.0 (research tool)"]
        return URLSession(configuration: configuration)
    }()

    static func captures(of url: URL, in archive: WebArchive) async throws -> [ArchiveCapture] {
        let address = url.absoluteString
        switch archive {
        case .wayback:
            return try await WaybackClient.captures(of: url).map {
                ArchiveCapture(archive: .wayback, timestamp: $0.timestamp, original: $0.original, viewerURL: $0.viewerURL, statusCode: $0.statusCode, mimeType: $0.mimeType, holder: nil)
            }
        case .ukWebArchive:
            let data = try await fetch("https://www.webarchive.org.uk/wayback/archive/timemap/link/\(address)", archive: archive)
            return parseLinkFormat(String(decoding: data, as: UTF8.self), archive: archive, original: url)
        case .memento:
            let data = try await fetch("https://timetravel.mementoweb.org/timemap/link/1/\(address)", archive: archive)
            return parseLinkFormat(String(decoding: data, as: UTF8.self), archive: archive, original: url)
        case .arquivo:
            let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? address
            let data = try await fetch("https://arquivo.pt/wayback/cdx?url=\(encoded)&output=json&limit=200", archive: archive)
            return parseCDX(data, archive: archive, viewerBase: "https://arquivo.pt/wayback/")
        case .commonCrawl:
            let index = try await latestCommonCrawlIndex()
            let encoded = address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? address
            let data = try await fetch("\(index)?url=\(encoded)&output=json&limit=100", archive: archive)
            return parseCDX(data, archive: archive, viewerBase: nil)
        }
    }

    private static func fetch(_ address: String, archive: WebArchive) async throws -> Data {
        guard let url = URL(string: address) else { throw Failure.unavailable(archive.title) }
        for attempt in 0..<2 {
            do {
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                // 404 means "never archived", which is an answer, not a failure.
                if status == 404 { return Data() }
                if (200..<300).contains(status) { return data }
                if status != 429, status < 500 { break }
            } catch {
                if attempt == 1 { throw Failure.unavailable(archive.title) }
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw Failure.unavailable(archive.title)
    }

    /// Common Crawl publishes a new index every month or so; the newest is listed first.
    private static func latestCommonCrawlIndex() async throws -> String {
        let data = try await fetch("https://index.commoncrawl.org/collinfo.json", archive: .commonCrawl)
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let api = list.first?["cdx-api"] as? String else { throw Failure.unavailable(WebArchive.commonCrawl.title) }
        return api
    }

    // MARK: - Parsing

    /// CDX results as either a JSON array of rows with a header row (Wayback) or one JSON object
    /// per line (pywb servers like Arquivo.pt and Common Crawl).
    static func parseCDX(_ data: Data, archive: WebArchive, viewerBase: String?) -> [ArchiveCapture] {
        func capture(timestamp: String?, original: String?, status: String?, mime: String?) -> ArchiveCapture? {
            guard let timestamp, let original, let url = URL(string: original) else { return nil }
            return ArchiveCapture(
                archive: archive,
                timestamp: timestamp,
                original: url,
                viewerURL: viewerBase.flatMap { URL(string: "\($0)\(timestamp)/\(original)") },
                statusCode: status.flatMap(Int.init),
                mimeType: mime,
                holder: nil
            )
        }
        if let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]], let header = rows.first {
            let column = { (name: String) in header.firstIndex(of: name) }
            return rows.dropFirst().compactMap { row in
                func value(_ name: String) -> String? { column(name).flatMap { $0 < row.count ? row[$0] : nil } }
                return capture(timestamp: value("timestamp"), original: value("original"), status: value("statuscode"), mime: value("mimetype"))
            }
        }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { line in
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
            return capture(
                timestamp: object["timestamp"] as? String,
                original: object["url"] as? String ?? object["original"] as? String,
                status: (object["status"] as? String) ?? (object["statuscode"] as? String),
                mime: (object["mime"] as? String) ?? (object["mimetype"] as? String)
            )
        }
    }

    /// Memento link-format (RFC 7089): `<uri>; rel="memento"; datetime="Thu, 10 Apr 2008 12:57:03 GMT", …`
    static func parseLinkFormat(_ text: String, archive: WebArchive, original: URL) -> [ArchiveCapture] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        var captures: [ArchiveCapture] = []
        for entry in text.split(separator: ",\n").flatMap({ $0.split(separator: "\n") }) {
            guard entry.contains("memento"), !entry.contains("timemap"), !entry.contains("timegate"),
                  let open = entry.firstIndex(of: "<"), let close = entry.firstIndex(of: ">"), open < close,
                  let uri = URL(string: String(entry[entry.index(after: open)..<close])),
                  let dateRange = entry.range(of: #"datetime="([^"]+)""#, options: .regularExpression) else { continue }
            let dateText = entry[dateRange].dropFirst("datetime=\"".count).dropLast()
            guard let date = formatter.date(from: String(dateText)) else { continue }
            let timestamp = ArchiveCapture.timestamp(from: date)
            // An aggregated timemap names each archive by the host of the copy.
            let host = uri.host()?.replacing("www.", with: "")
            captures.append(ArchiveCapture(archive: archive, timestamp: timestamp, original: original, viewerURL: uri, statusCode: nil, mimeType: nil, holder: archive == .memento ? host : nil))
        }
        return captures
    }
}
