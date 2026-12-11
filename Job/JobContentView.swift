import SwiftUI

/// The posts themselves, as a grid or a table, or an explanation when there's nothing to show.
struct JobContentView: View {
    @Environment(DownloadSession.self) private var session
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    let links: [PostLink]
    let layout: LinkLayout
    let isSearching: Bool

    var body: some View {
        if session.profile == nil, session.analysis == nil {
            ContentUnavailableView {
                Label("No Links Found", systemImage: "tablecells.badge.ellipsis")
            } description: {
                Text("None of the columns contain web links. If the links are in a column, choose it under Options.")
            }
        } else if links.isEmpty {
            if isSearching {
                ContentUnavailableView.search
            } else {
                ContentUnavailableView("Nothing Here", systemImage: "line.3.horizontal.decrease.circle", description: Text("No posts match this filter."))
            }
        } else {
            switch layout {
            case .grid:
                LinkGridView(links: links)
            case .table:
                if isCompact {
                    LinkListView(links: links)
                } else {
                    LinkTableView(links: links)
                }
            }
        }
    }

    /// A table squeezed into a narrow width only shows its first column.
    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }
}
