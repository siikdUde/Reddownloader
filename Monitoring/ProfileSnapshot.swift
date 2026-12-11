import Foundation

/// What a profile looked like when it was last opened, saved so the next visit can show what
/// changed. Only post metadata is kept, never media.
nonisolated struct ProfileSnapshot: Codable, Sendable {
    struct Post: Codable, Hashable, Sendable {
        let id: String
        let isComment: Bool
        let title: String
        let subreddit: String
        let created: Date?
        /// A ``PostVisibility`` raw value.
        let visibility: String
    }

    /// One past check, for the history chart.
    struct Check: Codable, Hashable, Sendable {
        let date: Date
        let total: Int
        let new: Int
        let takenDown: Int
    }

    let username: String
    let date: Date
    /// Whether the archive was searched, which decides which posts can be compared.
    let scannedArchive: Bool
    let includesComments: Bool
    let posts: [Post]
    var checks: [Check]

    init(profile: RedditProfile, date: Date = .now, checks: [Check] = []) {
        username = profile.username
        self.date = date
        scannedArchive = profile.scannedArchive
        includesComments = profile.includesComments
        self.checks = checks
        posts = profile.links.compactMap { link in
            guard let post = link.redditPost else { return nil }
            return Post(
                id: (post.kind == .comment ? "c-" : "") + post.postID,
                isComment: post.kind == .comment,
                title: post.title,
                subreddit: post.subreddit,
                created: post.created,
                visibility: post.visibility.rawValue
            )
        }
    }
}
