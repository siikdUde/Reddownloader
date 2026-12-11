import SwiftUI

/// One post in the grid: its thumbnail, title, where it came from, and how its download went.
struct LinkCard: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    let link: PostLink
    var localFile: URL?

    var body: some View {
        #if os(macOS)
        LinkCardContent(link: link, localFile: localFile)
            // Double-click is the Finder convention for opening; the context menu has the rest.
            .onTapGesture(count: 2, perform: reveal)
            // A single click shows the post in the inspector.
            .onTapGesture(count: 1, perform: inspect)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("Inspect"), inspect)
            .accessibilityAction(named: Text(FileRevealer.linkActionTitle), reveal)
        #else
        // A tap previews the saved files, or opens the post when nothing is saved yet.
        Button(action: open) {
            LinkCardContent(link: link, localFile: localFile)
        }
        .buttonStyle(.plain)
        #endif
    }

    private func inspect() {
        session.inspectedLinkID = link.id
    }

    private func reveal() {
        session.reveal(link)
    }

    private func open() {
        if !session.preview(link) {
            openURL(link.url)
        }
    }
}
