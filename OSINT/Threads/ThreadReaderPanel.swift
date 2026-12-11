import SwiftUI

/// Rebuilds a post's whole comment thread from the archive, including comments that were later
/// deleted, with the open user's comments highlighted and who they talked to.
struct ThreadReaderPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    private enum Scope: String, CaseIterable, Identifiable {
        case everything
        case userContext

        var id: Self { self }
        var title: LocalizedStringResource {
            switch self {
            case .everything: "Whole Thread"
            case .userContext: "Their Comments in Context"
            }
        }
    }

    @State private var input = ""
    @State private var postTitle = ""
    @State private var tree: ThreadTree?
    @State private var progress: Int?
    @State private var task: Task<Void, Never>?
    @State private var scope = Scope.everything
    @State private var collapsed = Set<String>()
    @State private var saved: URL?

    private var username: String { session.profile?.username ?? "" }

    /// The user's own posts, to pick from.
    private var posts: [PostLink] {
        (session.profile?.links ?? []).filter { $0.redditPost?.kind == .post }
    }

    var body: some View {
        HStack(spacing: 0) {
            postList
                .frame(width: 260)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                if let tree {
                    threadView(tree)
                } else if progress != nil {
                    ProgressView("Reading the thread from the archive… \(progress ?? 0)")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Choose a Post", systemImage: "bubble.left.and.bubble.right", description: Text("Pick one of their posts, or paste any Reddit post link or ID."))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save Thread", systemImage: "square.and.arrow.down", action: save)
                    .disabled(tree == nil)
            }
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var postList: some View {
        List(posts) { link in
            Button {
                if let id = link.redditPost?.postID {
                    load(id, title: link.displayTitle)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.displayTitle)
                        .lineLimit(2)
                    Text("r/\(link.redditPost?.subreddit ?? "") · \(link.redditPost?.created?.formatted(date: .abbreviated, time: .omitted) ?? "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(tree?.postID == link.redditPost?.postID ? Color.accentColor.opacity(0.15) : Color.clear)
        }
        .listStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 10) {
            TextField("Post link or ID", text: $input)
                .textFieldStyle(.roundedBorder)
                .onSubmit(loadInput)
            Button("Read", action: loadInput)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || progress != nil)
            if tree != nil {
                Picker("Show", selection: $scope) {
                    ForEach(Scope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if progress != nil {
                Button("Stop", systemImage: "stop.fill") {
                    task?.cancel()
                }
            }
        }
        .padding(10)
    }

    private func threadView(_ tree: ThreadTree) -> some View {
        let rows = visibleRows(tree)
        let interactions = tree.interactions(for: username)
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(postTitle.isEmpty ? "Post \(tree.postID)" : postTitle)
                        .font(.title3.bold())
                    Text("\(tree.comments.count) archived comments from \(tree.authors) people · \(tree.comments.count { $0.author.caseInsensitiveCompare(username) == .orderedSame }) by u/\(username)")
                        .foregroundStyle(.secondary)
                    HStack {
                        if let url = URL(string: "https://www.reddit.com/comments/\(tree.postID)/") {
                            Button("Open on Reddit", systemImage: "safari") { openURL(url) }
                        }
                        Button("Expand All") { collapsed = [] }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !interactions.isEmpty {
                    InsightCard(title: "Who u/\(username) Talked To", systemImage: "person.2.wave.2") {
                        ForEach(interactions.prefix(10)) { interaction in
                            HStack {
                                Text("u/\(interaction.author)")
                                Spacer()
                                Text("replied to \(interaction.repliedTo) · replied by \(interaction.repliedBy)")
                                    .font(.callout)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(rows) { row in
                        commentRow(row)
                    }
                }
            }
            .padding()
        }
    }

    private func commentRow(_ row: ThreadTree.Row) -> some View {
        let isUser = row.comment.author.caseInsensitiveCompare(username) == .orderedSame
        let isCollapsed = collapsed.contains(row.id)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if row.replyCount > 0 {
                    Button {
                        if isCollapsed { collapsed.remove(row.id) } else { collapsed.insert(row.id) }
                    } label: {
                        Image(systemName: isCollapsed ? "plus.circle" : "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isCollapsed ? Text("Show \(row.replyCount) replies") : Text("Hide replies"))
                }
                Text("u/\(row.comment.author)")
                    .bold()
                    .foregroundStyle(isUser ? Color.orange : Color.primary)
                Text(row.comment.created, format: .dateTime.month().day().hour().minute())
                    .foregroundStyle(.secondary)
                if let score = row.comment.score {
                    Text("\(score) points")
                        .foregroundStyle(.secondary)
                }
                if isCollapsed {
                    Text("\(row.replyCount) hidden")
                        .foregroundStyle(.tint)
                }
            }
            .font(.caption)
            Text(row.comment.body)
                .font(.callout)
                .foregroundStyle(row.comment.isRemovedText ? .secondary : .primary)
                .textSelection(.enabled)
        }
        .padding(8)
        .background(isUser ? Color.orange.opacity(0.12) : Color.clear, in: .rect(cornerRadius: 8))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(isUser ? Color.orange : Color.secondary.opacity(0.3))
                .frame(width: 2)
        }
        .padding(.leading, Double(min(row.depth, 10)) * 18)
        .contextMenu {
            Button("Copy Text", systemImage: "doc.on.doc") {
                Pasteboard.copy(row.comment.body)
            }
            if let url = row.comment.permalink {
                Button("Open Comment", systemImage: "safari") { openURL(url) }
            }
        }
    }

    /// Rows in the chosen scope, minus the replies under collapsed comments.
    private func visibleRows(_ tree: ThreadTree) -> [ThreadTree.Row] {
        let source = scope == .everything ? tree.rows : tree.context(for: username)
        var result: [ThreadTree.Row] = []
        var hiddenBelow: Int?
        for row in source {
            if let depth = hiddenBelow {
                if row.depth > depth { continue }
                hiddenBelow = nil
            }
            result.append(row)
            if collapsed.contains(row.id) {
                hiddenBelow = row.depth
            }
        }
        return result
    }

    // MARK: - Actions

    private func loadInput() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), let id = RedditPageReader.postID(from: url) {
            load(id, title: "")
        } else if text.range(of: #"^(t3_)?[a-z0-9]{5,10}$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            load(text.lowercased().replacing("t3_", with: ""), title: "")
        } else {
            session.errorMessage = String(localized: "That doesn’t look like a Reddit post link or ID.")
        }
    }

    private func load(_ postID: String, title: String) {
        task?.cancel()
        tree = nil
        collapsed = []
        saved = nil
        postTitle = title
        progress = 0
        task = Task {
            do {
                let comments = try await ArchiveClient.comments(onPost: postID) { count in
                    await MainActor.run {
                        progress = count
                    }
                }
                tree = ThreadTree(postID: postID, comments: comments)
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }

    private func save() {
        guard let tree, let folder = session.jobFolder?.appending(path: "Threads", directoryHint: .isDirectory) else { return }
        let file = folder.appending(path: "Thread \(tree.postID).html")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try tree.html(title: postTitle.isEmpty ? "Post \(tree.postID)" : postTitle, highlighting: username).write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
