import SwiftUI

/// One post in the compact list: a small thumbnail beside its title, source, and status.
struct LinkRow: View {
    @Environment(DownloadSession.self) private var session
    let link: PostLink

    var body: some View {
        HStack(spacing: 12) {
            PostThumbnail(link: link)
                .frame(width: Theme.rowThumbnailWidth)

            VStack(alignment: .leading, spacing: 2) {
                LinkTitleCell(link: link)
                    .font(.headline)
                Text(link.displaySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                LinkStatusView(status: session.displayStatus(for: link))
                    .font(.footnote)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
