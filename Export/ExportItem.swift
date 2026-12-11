import Foundation

/// A post with its details and saved files, ready to export or organize.
nonisolated struct ExportItem: Sendable {
    let postID: String
    let isComment: Bool
    let created: Date?
    let subreddit: String
    let visibility: String
    let title: String
    let url: URL
    let files: [URL]

    /// Every post in the job, with the files saved for it.
    @MainActor
    static func items(from session: DownloadSession) -> [ExportItem] {
        let filesByLink = session.savedFilesByLink()
        return session.links.map { link in
            let post = link.redditPost
            return ExportItem(
                postID: post?.postID ?? String(link.rowNumber),
                isComment: post?.kind == .comment,
                created: post?.created,
                subreddit: post?.subreddit ?? link.host,
                visibility: post?.visibility.rawValue ?? "",
                title: link.displayTitle,
                url: link.url,
                files: filesByLink[link.id] ?? []
            )
        }
    }
}
