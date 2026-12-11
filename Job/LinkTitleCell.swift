import SwiftUI

/// A table cell with the post's badges and its title, or its link for CSV rows.
struct LinkTitleCell: View {
    let link: PostLink

    var body: some View {
        HStack(spacing: 6) {
            if let post = link.redditPost {
                if post.kind == .comment {
                    VisibilityBadge.comment
                } else if post.visibility != .visible {
                    VisibilityBadge(visibility: post.visibility)
                }
            }
            Text(text)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(link.url.absoluteString)
        }
    }

    private var text: String {
        if let title = link.redditPost?.title, !title.isEmpty {
            return title
        }
        return link.url.absoluteString
    }
}
