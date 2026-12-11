import SwiftUI

/// Searches every user ever opened in the app, from their saved snapshots: find a title or a
/// community across all of them at once, and see which communities many of them share.
struct LibrarySearchPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var snapshots: [ProfileSnapshot] = []
    @State private var isLoading = true
    @State private var query = ""
    @State private var status: PostVisibility?
    @State private var commentsOnly = false

    private struct Match: Identifiable {
        let username: String
        let post: ProfileSnapshot.Post
        var id: String { username + post.id }
    }

    private var matches: [Match] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty || status != nil || commentsOnly else { return [] }
        return snapshots.flatMap { snapshot in
            snapshot.posts.compactMap { post -> Match? in
                guard trimmed.isEmpty || post.title.localizedStandardContains(trimmed) || post.subreddit.localizedStandardContains(trimmed) else { return nil }
                guard status == nil || post.visibility == status?.rawValue else { return nil }
                guard !commentsOnly || post.isComment else { return nil }
                return Match(username: snapshot.username, post: post)
            }
        }
    }

    var body: some View {
        let matches = matches

        VStack(spacing: 0) {
            searchBar(count: matches.count)
            Divider()
            if isLoading {
                ProgressView("Reading the library…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if snapshots.isEmpty {
                ContentUnavailableView("Library Is Empty", systemImage: "books.vertical", description: Text("Every Reddit user you open is added to the library automatically."))
            } else if matches.isEmpty, query.isEmpty, status == nil, !commentsOnly {
                LibraryOverview(snapshots: snapshots)
            } else if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                results(matches)
            }
        }
        .task {
            snapshots = await SnapshotStore.all()
            isLoading = false
        }
    }

    private func searchBar(count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search titles and communities across \(snapshots.count) users", text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
            Picker("Status", selection: $status) {
                Text("Any status").tag(PostVisibility?.none)
                ForEach([PostVisibility.visible, .hidden, .removed, .deleted], id: \.self) { visibility in
                    Text(visibility.title).tag(PostVisibility?.some(visibility))
                }
            }
            .fixedSize()
            Toggle("Comments only", isOn: $commentsOnly)
                .toggleStyle(.button)
            if count > 0 {
                Text("\(count) matches")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
        }
        .padding()
    }

    private func results(_ matches: [Match]) -> some View {
        let byUser = Dictionary(grouping: matches, by: \.username)

        return List {
            ForEach(byUser.keys.sorted { byUser[$0, default: []].count > byUser[$1, default: []].count }, id: \.self) { username in
                Section {
                    ForEach(byUser[username, default: []].prefix(50)) { match in
                        ChangeRow(
                            post: match.post,
                            detail: String(localized: PostVisibility(rawValue: match.post.visibility)?.title ?? "Visible"),
                            tint: PostVisibility(rawValue: match.post.visibility).map { VisibilityPalette.color(for: $0) } ?? .green
                        )
                    }
                } header: {
                    HStack {
                        Text("u/\(username)")
                            .bold()
                        Text("\(byUser[username, default: []].count) matches")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open User", systemImage: "arrow.up.forward.circle") {
                            session.activePanel = nil
                            session.openProfiles(username)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .listStyle(.inset)
    }
}
