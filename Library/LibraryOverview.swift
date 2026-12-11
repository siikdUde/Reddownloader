import SwiftUI

/// What the library holds before anything is searched: totals, the communities shared by the
/// most users, and the busiest users.
struct LibraryOverview: View {
    let snapshots: [ProfileSnapshot]

    @Environment(DownloadSession.self) private var session

    private var sharedCommunities: [(name: String, count: Int)] {
        var users: [String: Set<String>] = [:]
        for snapshot in snapshots {
            for post in snapshot.posts where !post.subreddit.isEmpty {
                users[post.subreddit, default: []].insert(snapshot.username)
            }
        }
        return users.map { ($0.key, $0.value.count) }
            .filter { $0.1 > 1 }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
            .prefix(12)
            .map { (name: "r/\($0.0)", count: $0.1) }
    }

    var body: some View {
        let shared = sharedCommunities
        let totalPosts = snapshots.reduce(0) { $0 + $1.posts.count }
        let takenDown = snapshots.reduce(0) { total, snapshot in total + snapshot.posts.count { $0.visibility != PostVisibility.visible.rawValue } }

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    IntelTile(title: "Users", value: snapshots.count.formatted(), systemImage: "person.3.fill",
                              explanation: "Every Reddit user opened in the app, kept as a snapshot of their posts’ details.")
                    IntelTile(title: "Posts Indexed", value: totalPosts.formatted(), systemImage: "doc.text.magnifyingglass", tint: .blue,
                              explanation: "Posts and comments with media across all users, searchable by title and community.")
                    IntelTile(title: "Taken Down", value: takenDown.formatted(), systemImage: "eye.slash.fill", tint: .red,
                              explanation: "Posts across all users that are hidden, removed, or deleted.")
                }
                .staggeredEntrance(0)

                if !shared.isEmpty {
                    InsightCard(title: "Communities Shared by Several Users", systemImage: "person.3.sequence") {
                        RankedBarChart(items: shared, tint: Theme.redditTint)
                    }
                    .staggeredEntrance(1)
                }

                InsightCard(title: "Users", systemImage: "books.vertical") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(snapshots.sorted { $0.posts.count > $1.posts.count }.prefix(30), id: \.username) { snapshot in
                            HStack {
                                Text("u/\(snapshot.username)")
                                    .bold()
                                Text("\(snapshot.posts.count) posts · opened \(snapshot.date.formatted(.relative(presentation: .named)))")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Open", systemImage: "arrow.up.forward.circle") {
                                    session.activePanel = nil
                                    session.openProfiles(snapshot.username)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
                .staggeredEntrance(2)
            }
            .padding()
        }
    }
}
