import SwiftUI

/// Posts as thumbnail cards that reflow with the window's width.
struct LinkGridView: View {
    let links: [PostLink]

    @Environment(DownloadSession.self) private var session
    /// The first downloaded file for each post, read with one folder listing and refreshed as
    /// posts finish downloading.
    @State private var previews: [PostLink.ID: URL] = [:]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.gridCardWidth), spacing: Theme.cardSpacing)], spacing: Theme.cardSpacing) {
                ForEach(links) { link in
                    LinkCard(link: link, localFile: previews[link.id])
                }
            }
            .padding()
        }
        .task(id: "\(session.jobTitle)|\(session.completedCount)|\(session.isRunning)") {
            previews = session.savedFilesByLink().compactMapValues(\.first)
        }
    }
}
