import SwiftUI

/// Posts as a list, used instead of the table where there's only room for one column.
struct LinkListView: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    let links: [PostLink]

    var body: some View {
        List(links) { link in
            Button {
                open(link)
            } label: {
                LinkRow(link: link)
            }
            .buttonStyle(.plain)
            .contextMenu {
                LinkActions(link: link)
            }
            .swipeActions(edge: .trailing) {
                Button("Copy Link", systemImage: "doc.on.doc") {
                    Pasteboard.copy(link.url.absoluteString)
                }
                .tint(.blue)
            }
        }
        .listStyle(.plain)
    }

    /// Previews the saved files, or opens the post when nothing is saved yet.
    private func open(_ link: PostLink) {
        if !session.preview(link) {
            openURL(link.url)
        }
    }
}
