import Foundation

extension PostLink {
    /// The post's title, or the link's file or site name for CSV rows.
    var displayTitle: String {
        if let title = redditPost?.title, !title.isEmpty {
            return title
        }
        return url.lastPathComponent.isEmpty ? host : url.lastPathComponent
    }

    /// Where the post came from and when, e.g. `r/pics · Dec 5, 2026` or `example.com · row 12`.
    var displaySubtitle: String {
        var parts: [String] = []
        if let subreddit = redditPost?.subreddit, !subreddit.isEmpty {
            parts.append("r/\(subreddit)")
        } else {
            parts.append(host)
        }
        if let created = redditPost?.created {
            parts.append(created.formatted(.dateTime.year().month(.abbreviated).day()))
        } else if redditPost == nil {
            parts.append(String(localized: "row \(rowNumber)"))
        }
        return parts.joined(separator: " · ")
    }
}
