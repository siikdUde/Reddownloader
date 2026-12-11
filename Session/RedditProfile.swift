import Foundation

/// A Reddit user's media posts, merged from their live profile and, optionally, the archive.
nonisolated struct RedditProfile: Sendable {
    let username: String

    /// Newest first. Row numbers count from 1 in this order.
    let links: [PostLink]

    /// The posts read from the profile, kept so an archive scan can be added without rereading it.
    let livePosts: [RedditProfileReader.Post]

    /// Whether the archive was searched for deleted, removed, and hidden posts.
    let scannedArchive: Bool

    /// Whether the archive was searched for images in the user's comments.
    let includesComments: Bool

    /// Why the live profile couldn't be read, e.g. a suspended account, when only archived posts were found.
    let accountNote: String?

    init(
        username: String,
        livePosts: [RedditProfileReader.Post],
        archivedPosts: [RedditArchive.Post]?,
        archivedComments: [RedditArchive.Post]? = nil,
        accountNote: String? = nil
    ) {
        self.username = username
        self.livePosts = livePosts
        self.scannedArchive = archivedPosts != nil
        self.includesComments = archivedComments != nil
        self.accountNote = accountNote

        var archivedByID: [String: RedditArchive.Post] = [:]
        for post in archivedPosts ?? [] {
            archivedByID[post.id] = post
        }

        var entries: [(url: URL, info: RedditPostInfo)] = []
        var liveIDs = Set<String>()

        for post in livePosts {
            liveIDs.insert(post.id)
            let archived = archivedByID[post.id]
            // Text posts count only if the archive found media inside them.
            guard post.isMediaPost || archived != nil else { continue }

            let url = post.isMediaPost ? post.url : post.permalink
            let mediaURLs = archived?.mediaURLs ?? []
            let info = RedditPostInfo(
                postID: post.id,
                created: post.created ?? archived?.created,
                title: post.title,
                subreddit: post.subreddit,
                // Moderator-removed posts often still show on the author's profile; the archive knows better.
                visibility: post.isRemoved || archived?.removedBy != nil ? .removed : .visible,
                archivedMediaURLs: mediaURLs,
                isVideo: MediaHost.isVideo(url) || mediaURLs.contains(where: MediaHost.isVideo)
            )
            entries.append((url, info))
        }

        for post in (archivedPosts ?? []) where !liveIDs.contains(post.id) {
            entries.append((post.permalink, Self.info(for: post, visibility: PostVisibility(removedBy: post.removedBy))))
        }

        // The archive keeps comments as written, but can't tell whether they're still up.
        for comment in archivedComments ?? [] {
            entries.append((comment.permalink, Self.info(for: comment, visibility: .visible)))
        }

        // Posts and comments have separate ID sequences, so dates order them; IDs break ties.
        entries.sort { first, second in
            let firstDate = first.info.created ?? .distantPast
            let secondDate = second.info.created ?? .distantPast
            return firstDate == secondDate ? first.info.sortKey > second.info.sortKey : firstDate > secondDate
        }
        links = entries.enumerated().map { offset, entry in
            PostLink(id: offset, rowNumber: offset + 1, indexInRow: 1, url: entry.url, redditPost: entry.info)
        }
    }

    func count(of visibility: PostVisibility) -> Int {
        links.count { $0.redditPost?.visibility == visibility && $0.redditPost?.kind == .post }
    }

    var commentCount: Int {
        links.count { $0.redditPost?.kind == .comment }
    }

    /// The subreddits posted to, most used first, for the subreddit filter.
    var subreddits: [String] {
        var tally: [String: Int] = [:]
        for link in links {
            if let subreddit = link.redditPost?.subreddit, !subreddit.isEmpty {
                tally[subreddit, default: 0] += 1
            }
        }
        return tally.sorted { ($0.value, $1.key.lowercased()) > ($1.value, $0.key.lowercased()) }.map(\.key)
    }

    private static func info(for post: RedditArchive.Post, visibility: PostVisibility) -> RedditPostInfo {
        RedditPostInfo(
            postID: post.id,
            kind: post.kind,
            created: post.created,
            title: post.title,
            subreddit: post.subreddit,
            visibility: visibility,
            archivedMediaURLs: post.mediaURLs,
            isVideo: post.mediaURLs.contains(where: MediaHost.isVideo)
        )
    }
}
