import Foundation

/// One unique post link found in the CSV.
nonisolated struct PostLink: Identifiable, Hashable, Sendable {
    /// The link's position in the analysis, which doubles as its index in `LinkAnalysis.links`.
    let id: Int

    /// The spreadsheet row number, where the header is row 1.
    let rowNumber: Int

    /// 1-based position of this link when a single cell holds several links.
    let indexInRow: Int

    let url: URL

    /// Set for posts listed from a Reddit profile instead of a CSV.
    var redditPost: RedditPostInfo? = nil

    var host: String {
        let host = url.host(percentEncoded: false) ?? "unknown-host"
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
