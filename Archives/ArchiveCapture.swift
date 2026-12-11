import Foundation

/// One saved copy of a web address in some web archive.
nonisolated struct ArchiveCapture: Hashable, Sendable {
    let archive: WebArchive
    /// The 14-digit timestamp most archives use, e.g. `20230517140322`.
    let timestamp: String
    let original: URL
    /// The archive's own page for this copy.
    let viewerURL: URL?
    let statusCode: Int?
    let mimeType: String?
    /// For aggregated results, the archive that actually holds the copy, e.g. `webarchive.loc.gov`.
    let holder: String?

    var date: Date? {
        Self.date(fromTimestamp: timestamp)
    }

    /// The saved bytes as captured, without the archive's banner. Archives built on Wayback or
    /// pywb serve these when `id_` follows the timestamp.
    var rawURL: URL? {
        // Replay addresses may already carry a mode after the timestamp, like `mp_` or `im_`.
        guard let viewer = viewerURL?.absoluteString,
              let match = viewer.firstMatch(of: /\/(\d{14})[a-z]{0,3}_?\//) else { return nil }
        return URL(string: viewer.replacingCharacters(in: match.range, with: "/\(match.output.1)id_/"))
    }

    static func date(fromTimestamp timestamp: String) -> Date? {
        let digits = Array(timestamp.prefix(14))
        guard digits.count >= 8 else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        func number(_ range: Range<Int>) -> Int? {
            range.upperBound <= digits.count ? Int(String(digits[range])) : 0
        }
        return utc.date(from: DateComponents(
            year: number(0..<4), month: number(4..<6), day: number(6..<8),
            hour: number(8..<10), minute: number(10..<12), second: number(12..<14)
        ))
    }

    static func timestamp(from date: Date) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02d%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
