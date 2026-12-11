import SwiftUI

/// Recovers what an account deleted or rewrote. Every archived post and comment is checked
/// against Reddit's live copy, and edits are shown word by word: struck-through text is what the
/// author took out, highlighted text is what they put in.
struct EditRecoveryPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    private enum Filter: Hashable {
        case changes
        case fate(RecoveredItem.Fate)
        case all
    }

    @AppStorage(ToolPanel.usernameHandoffKey) private var handoff = ""
    @State private var username = ""
    @State private var limit = 1_000
    @State private var includesPosts = true
    @State private var items: [RecoveredItem] = []
    @State private var filter = Filter.changes
    @State private var progress: String?
    @State private var task: Task<Void, Never>?
    @State private var client = RedditLiveClient()
    @State private var log = ResearchLog()
    @State private var saved: URL?
    /// Edited comments whose page no longer shows them, so they aren't fetched again.
    @State private var unreachable = Set<String>()

    private var shown: [RecoveredItem] {
        switch filter {
        case .changes: items.filter(\.fate.isChange)
        case .fate(let fate): items.filter { $0.fate == fate }
        case .all: items
        }
    }

    private static let compareBatch = 25

    private var pendingEdits: [RecoveredItem] {
        items.filter { $0.fate == .edited && $0.isComment && $0.liveText == nil && !unreachable.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.cardSpacing) {
                form
                if !items.isEmpty {
                    summary
                    Picker("Show", selection: $filter) {
                        Text("All Changes").tag(Filter.changes)
                        ForEach(RecoveredItem.Fate.allCases) { fate in
                            Text(fate.title).tag(Filter.fate(fate))
                        }
                        Text("Everything").tag(Filter.all)
                    }
                    .fixedSize()
                    if !pendingEdits.isEmpty {
                        HStack {
                            Button("Compare Current Wording", systemImage: "text.badge.checkmark", action: compareEdits)
                                .disabled(progress != nil)
                            Text("Opens the newest \(min(pendingEdits.count, Self.compareBatch)) of \(pendingEdits.count) edited comments on Reddit to show exactly what changed.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(shown.prefix(500)) { item in
                        row(item)
                    }
                    if shown.count > 500 {
                        Text("Showing the newest 500. Save CSV for all \(shown.count).")
                            .foregroundStyle(.secondary)
                    }
                }
                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(items.isEmpty)
            }
        }
        .onAppear {
            if !handoff.isEmpty {
                username = handoff
                handoff = ""
            }
        }
        .onDisappear {
            task?.cancel()
            client.close()
        }
    }

    private var form: some View {
        InsightCard(title: "Account", systemImage: "eraser.line.dashed") {
            HStack {
                TextField("Username or profile link", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(run)
                Picker("Check", selection: $limit) {
                    Text("Newest 250 of each").tag(250)
                    Text("Newest 1,000 of each").tag(1_000)
                    Text("Newest 5,000 of each").tag(5_000)
                }
                .fixedSize()
            }
            Toggle("Also check posts for takedowns", isOn: $includesPosts)
            HStack {
                if let progress {
                    ProgressView()
                        .controlSize(.small)
                    Text(progress)
                        .foregroundStyle(.secondary)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Recover", systemImage: "arrow.uturn.backward.circle", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(RedditProfileReader.username(from: username) == nil)
                }
            }
            Text("Only what the archive saved before it changed can be recovered. Comments archived after they were deleted are listed but have no original text.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        MetricGrid {
            MetricTile(title: "Checked", value: items.count.formatted(), systemImage: "checklist")
            ForEach(RecoveredItem.Fate.allCases.filter(\.isChange)) { fate in
                let count = items.count { $0.fate == fate }
                MetricTile(
                    title: LocalizedStringKey(String(localized: fate.title)),
                    value: count.formatted(),
                    detail: items.isEmpty ? nil : (Double(count) / Double(items.count)).formatted(.percent.precision(.fractionLength(0))),
                    systemImage: fate.systemImage,
                    tint: fate == .edited ? .orange : .red
                )
            }
        }
    }

    private func row(_ item: RecoveredItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(item.fate.title, systemImage: item.fate.systemImage)
                    .font(.callout.bold())
                    .foregroundStyle(item.fate.isChange ? (item.fate == .edited ? .orange : .red) : .secondary)
                Text(verbatim: "\(item.isComment ? "💬" : "📄") r/\(item.subreddit) · \(item.created.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if let permalink = item.permalink {
                    Button("Open", systemImage: "safari") { openURL(permalink) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                Button("Copy Original", systemImage: "doc.on.doc") { Pasteboard.copy(item.archivedText) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            if item.fate == .edited, let live = item.liveText {
                Text(diffText(EditRecovery.diff(from: EditRecovery.plain(item.archivedText), to: live)))
                    .textSelection(.enabled)
            } else {
                Text(item.archivedText)
                    .textSelection(.enabled)
                    .lineLimit(12)
                if item.fate == .edited {
                    Text(unreachable.contains(item.id) ? "The original wording. Reddit no longer shows this comment, so the edit can’t be compared." : "The original wording, before the edit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(Theme.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private func diffText(_ runs: [DiffRun]) -> AttributedString {
        var text = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            switch run.kind {
            case .same:
                break
            case .removed:
                piece.strikethroughStyle = .single
                piece.foregroundColor = .red
            case .added:
                piece.backgroundColor = .green.opacity(0.25)
            }
            text += piece
        }
        return text
    }

    private func run() {
        guard let name = RedditProfileReader.username(from: username) else { return }
        let limit = limit
        let includesPosts = includesPosts
        items = []
        saved = nil
        filter = .changes
        progress = String(localized: "Reading the archive…")
        unreachable = []
        task = Task {
            do {
                let found = try await EditRecovery.items(byAuthor: name, includesPosts: includesPosts, limit: limit) { message in
                    await MainActor.run { progress = message }
                }
                withAnimation(Theme.animation) {
                    items = found
                }
                let tally = RecoveredItem.Fate.allCases
                    .map { fate in "\(String(localized: fate.title)): \(found.count { $0.fate == fate })" }
                    .joined(separator: "; ")
                log.add(ResearchEntry(
                    kind: .finding,
                    title: String(localized: "Deleted & edited check: u/\(name)"),
                    body: String(localized: "Checked \(found.count) archived items. \(tally)."),
                    account: name
                ))
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }

    /// Fetches the current wording of the next batch of edited comments from their pages.
    private func compareEdits() {
        let batch = Array(pendingEdits.prefix(Self.compareBatch))
        task = Task {
            for (index, item) in batch.enumerated() {
                progress = String(localized: "Comparing \(index + 1) of \(batch.count)…")
                do {
                    let live = try await client.comment(id: String(item.id.dropFirst(3)), postID: item.postID, subreddit: item.subreddit)
                    if let live, !live.body.isEmpty, live.body != "[deleted]", live.body != "[removed]",
                       let position = items.firstIndex(where: { $0.id == item.id }) {
                        items[position].liveText = live.body
                    } else {
                        unreachable.insert(item.id)
                    }
                } catch is CancellationError {
                    break
                } catch {
                    unreachable.insert(item.id)
                }
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.outputFolder, let name = RedditProfileReader.username(from: username) else { return }
        let file = folder.appending(path: "u-\(name) deleted and edited \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try EditRecovery.csv(items).write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
