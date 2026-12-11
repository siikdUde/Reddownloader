import Foundation

/// Summary of the links found in one column of a CSV table.
nonisolated struct LinkAnalysis: Sendable {
    /// Unique links, in the order they first appear.
    let links: [PostLink]
    let rowCount: Int
    let rowsWithoutLinks: Int
    let duplicateLinks: Int
    let hosts: [HostCount]

    @concurrent static func analyze(_ table: CSVTable, column: Int) async -> LinkAnalysis {
        let detector = LinkDetector()
        var links: [PostLink] = []
        var seen = Set<String>()
        var rowsWithoutLinks = 0
        var duplicateLinks = 0
        var hostTally: [String: Int] = [:]

        for (rowIndex, row) in table.rows.enumerated() {
            let cell = column < row.count ? row[column] : ""
            let urls = detector.urls(in: cell)

            if urls.isEmpty {
                rowsWithoutLinks += 1
                continue
            }

            for (offset, url) in urls.enumerated() {
                guard seen.insert(url.absoluteString).inserted else {
                    duplicateLinks += 1
                    continue
                }

                let link = PostLink(id: links.count, rowNumber: rowIndex + 2, indexInRow: offset + 1, url: url)
                links.append(link)
                hostTally[link.host, default: 0] += 1
            }
        }

        let hosts = hostTally
            .map { HostCount(host: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.host) > ($1.count, $0.host) }

        return LinkAnalysis(
            links: links,
            rowCount: table.rows.count,
            rowsWithoutLinks: rowsWithoutLinks,
            duplicateLinks: duplicateLinks,
            hosts: hosts
        )
    }
}
