import SwiftUI

/// Opens the date and subreddit filters for a Reddit profile, and shows when any are active.
struct ProfileFilterButton: View {
    @Environment(DownloadSession.self) private var session
    @State private var isShowingFilters = false

    var body: some View {
        Button(title, systemImage: activeCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle", action: show)
            .buttonStyle(.glass)
            .tint(activeCount > 0 ? .accentColor : nil)
            .help("Only download posts from certain dates or subreddits")
            .popover(isPresented: $isShowingFilters, arrowEdge: .bottom) {
                ProfileFilterForm()
                    .presentationDetents([.medium, .large])
                    .presentationCompactAdaptation(.sheet)
            }
    }

    private var activeCount: Int {
        (session.options.limitsDates ? 1 : 0) + (session.options.subreddits.isEmpty ? 0 : 1)
    }

    private var title: String {
        activeCount > 0 ? String(localized: "Filters (\(activeCount))") : String(localized: "Filters")
    }

    private func show() {
        isShowingFilters = true
    }
}
