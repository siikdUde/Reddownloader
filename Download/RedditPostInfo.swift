import Foundation

/// Whether a Reddit post can still be seen on its author's profile.
nonisolated enum PostVisibility: String, Hashable, Sendable {
    case visible
    /// In the archive but not on the profile: hidden by the user, in a private or banned
    /// subreddit, or older than the profile lists.
    case hidden
    /// Taken down by moderators, AutoModerator, or Reddit.
    case removed
    /// Deleted by its author.
    case deleted

    var title: LocalizedStringResource {
        switch self {
        case .visible: "Visible"
        case .hidden: "Hidden"
        case .removed: "Removed"
        case .deleted: "Deleted"
        }
    }

    /// Maps the archive's `removed_by_category` for a post that's missing from the profile.
    init(removedBy category: String?) {
        switch category {
        case nil: self = .hidden
        case "deleted", "author": self = .deleted
        default: self = .removed
        }
    }
}

/// Extra details for links that come from a Reddit profile rather than a CSV.
nonisolated struct RedditPostInfo: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case post
        /// Images attached to or linked from one of the user's comments.
        case comment
    }

    let postID: String
    var kind = Kind.post
    let created: Date?
    var title = ""
    /// Without the `r/` prefix.
    var subreddit = ""
    let visibility: PostVisibility

    /// Media links saved by the archive, used when the post can't be read on Reddit any more.
    let archivedMediaURLs: [URL]

    /// Whether the post is a video or animation, judged by its link and archived media.
    var isVideo = false

    /// Reddit's base-36 IDs grow over time, so they order posts of the same kind even without a date.
    var sortKey: Int {
        Int(postID, radix: 36) ?? 0
    }
}
