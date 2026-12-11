import SwiftUI

/// The context-menu commands for a post, shared by the grid, the table, and the list.
struct LinkActions: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    let link: PostLink

    var body: some View {
        Button("Inspect", systemImage: "sidebar.trailing", action: inspect)
        AddToCaseMenu(link: link)
        Divider()
        if session.hasSavedFiles(link) {
            Button("Preview Files", systemImage: "eye", action: preview)
            ShareLink(items: session.savedFiles(for: link)) {
                Label("Share Files…", systemImage: "square.and.arrow.up")
            }
            Divider()
        }
        Button("Open Post in Browser", systemImage: "safari", action: open)
        Button(FileRevealer.linkActionTitle, systemImage: "folder", action: reveal)
            .disabled(session.jobFolder == nil)
        Button("Copy Link", systemImage: "doc.on.doc", action: copy)
    }

    private func inspect() {
        session.inspectedLinkID = link.id
    }

    private func preview() {
        session.preview(link)
    }

    private func open() {
        openURL(link.url)
    }

    private func reveal() {
        session.reveal(link)
    }

    private func copy() {
        Pasteboard.copy(link.url.absoluteString)
    }
}
