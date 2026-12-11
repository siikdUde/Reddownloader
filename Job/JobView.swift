import SwiftUI

/// The open job: its header and filters float above a grid or table of posts, with progress below.
struct JobView: View {
    @Environment(DownloadSession.self) private var session
    @State private var filter = LinkFilter.all
    @State private var searchText = ""
    @AppStorage("linkLayout") private var layout = LinkLayout.grid
    @State private var isInspectorPresented = false

    var body: some View {
        let links = shownLinks()

        JobContentView(links: links, layout: layout, isSearching: !searchText.isEmpty)
            .id(layout)
            .transition(.blurReplace)
            .animation(Theme.animation, value: layout)
            .safeAreaBar(edge: .top) {
                // One container so the nearby glass chips, notice, and buttons render together.
                // Spacing stays below the 8-point chip gap so the shapes don't merge.
                GlassEffectContainer(spacing: 4) {
                    VStack(alignment: .leading, spacing: 12) {
                        JobHeaderView()
                        JobNoticeView()
                        SmartSearchBanner()
                        FilterBar(filter: $filter, layout: $layout)
                        SuggestedToolsBar()
                    }
                }
                .padding([.horizontal, .top])
                .padding(.bottom, 8)
            }
            .safeAreaBar(edge: .bottom) {
                if session.hasStarted {
                    ProgressFooterView()
                }
            }
            .searchable(text: $searchText, placement: .toolbar, prompt: searchPrompt)
            .searchSuggestions {
                // Things Vision found in the pictures, so it's clear what smart search can find.
                if searchText.isEmpty {
                    ForEach(session.smartSearch.topLabels, id: \.self) { label in
                        Label(label.capitalized, systemImage: "sparkle.magnifyingglass")
                            .searchCompletion(label)
                    }
                }
            }
            .inspector(isPresented: $isInspectorPresented) {
                PostInspector(links: links)
                    .inspectorColumnWidth(min: 280, ideal: 340, max: 480)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Inspector", systemImage: "sidebar.trailing") {
                        isInspectorPresented.toggle()
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show details of the selected post")
                }
            }
            .onChange(of: session.inspectedLinkID) { _, id in
                if id != nil {
                    isInspectorPresented = true
                }
            }
            .onChange(of: isInspectorPresented) { _, isPresented in
                if !isPresented {
                    session.inspectedLinkID = nil
                }
            }
            .onChange(of: session.jobTitle) {
                filter = .all
                searchText = ""
                session.inspectedLinkID = nil
            }
            .onChange(of: session.smartSearch.hasInsights) { _, hasInsights in
                if !hasInsights, filter == .highlights {
                    filter = .all
                }
            }
    }

    /// The links that pass the quick filter and the search text.
    private func shownLinks() -> [PostLink] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return session.links.filter { link in
            let insight = session.smartSearch.insight(for: link.id)
            guard filter.matches(link, status: session.displayStatus(for: link), insight: insight) else { return false }
            guard !query.isEmpty else { return true }
            let post = link.redditPost
            let matchesText = [post?.title, post?.subreddit, link.url.absoluteString]
                .compactMap(\.self)
                .contains { $0.localizedStandardContains(query) }
            // Smart search: what's in the pictures, and any words written in them.
            return matchesText || insight?.matches(query) == true
        }
    }

    private var searchPrompt: Text {
        session.smartSearch.hasInsights
            ? Text("Titles, things in photos, or text in images")
            : Text("Titles, subreddits, or links")
    }
}
