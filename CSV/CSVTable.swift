import Foundation

/// The parsed contents of a CSV file: a header row plus data rows.
nonisolated struct CSVTable: Sendable {
    let fileName: String
    let headers: [String]
    let rows: [[String]]

    var baseName: String {
        (fileName as NSString).deletingPathExtension
    }

    /// The column whose cells most look like links to images or galleries, judged by content
    /// rather than header name. Returns `nil` when no column contains any web links.
    var defaultLinkColumn: Int? {
        let detector = LinkDetector()
        // A sample keeps this quick for very large files.
        let sample = rows.prefix(500)
        var best: (column: Int, score: Double)?

        for column in headers.indices {
            var score = 0.0
            for row in sample where column < row.count {
                score += detector.urls(in: row[column]).map(Self.linkScore).max() ?? 0
            }
            guard score > 0 else { continue }

            // Header names only break near-ties, e.g. between two columns of the same links.
            if Self.linkHeaderHints.contains(where: Self.normalized(headers[column]).contains) {
                score *= 1.1
            }
            if score > (best?.score ?? 0) {
                best = (column, score)
            }
        }

        return best?.column
    }

    private static let linkHeaderHints = ["url", "link", "image", "media", "gallery", "post"]

    private static let imageHosts: Set<String> = [
        "i.redd.it", "preview.redd.it", "i.imgur.com", "imgur.com", "pbs.twimg.com", "i.ibb.co", "redgifs.com"
    ]

    /// Direct images and galleries score highest, post pages next, and other links (profiles,
    /// home pages, external sites) lowest, so a column of avatars or homepages isn't chosen.
    private static func linkScore(_ url: URL) -> Double {
        let host = url.host()?.lowercased() ?? ""
        let path = url.path().lowercased()

        if ImageLinkExtractor.hasImageExtension(url.absoluteString) || imageHosts.contains(host) || path.contains("/gallery/") {
            return 3
        }
        if RedditPageReader.postID(from: url) != nil || ["/comments/", "/p/", "/status/", "/post/", "/posts/", "/a/"].contains(where: path.contains) {
            return 2
        }
        return 1
    }

    @concurrent static func load(from url: URL) async throws -> CSVTable {
        let data = try Data(contentsOf: url)
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)

        var rows = CSVParser.parse(text)
        guard !rows.isEmpty else {
            throw CSVError.empty
        }

        let headers = rows.removeFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return CSVTable(fileName: url.lastPathComponent, headers: headers, rows: rows)
    }

    private static func normalized(_ header: String) -> String {
        header
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacing(" ", with: "_")
            .replacing("-", with: "_")
    }
}

nonisolated enum CSVError: LocalizedError {
    case empty

    var errorDescription: String? {
        switch self {
        case .empty: "The file doesn’t contain any rows."
        }
    }
}
