import Charts
import SwiftUI

/// The open user's full comment history from the Reddit archive (text, not just media), with
/// where and when they comment, recurring words, their busiest threads, and a searchable list.
struct CommentExplorerPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var study: CommentStudy?
    @State private var fetched: Date?
    @State private var progress: String?
    @State private var sources = ArchiveSelection.all
    @State private var coverage: RedditArchives.Merged<ArchivedComment>?
    @State private var task: Task<Void, Never>?
    @State private var query = ""
    @State private var community: String?
    @State private var saved: URL?

    private var username: String { session.profile?.username ?? "" }
    private var cacheName: String { "comments-\(username.lowercased()).json" }

    private struct Cached: Codable {
        let fetched: Date
        let comments: [ArchivedComment]
    }

    private var shown: [ArchivedComment] {
        guard let study else { return [] }
        return study.comments.filter { comment in
            (community == nil || comment.subreddit == community)
                && (query.isEmpty || comment.body.localizedStandardContains(query))
        }
    }

    var body: some View {
        Group {
            if let study {
                results(study)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 48))
                        .foregroundStyle(.tint)
                    Text("Reads every comment u/\(username) wrote from Reddit archives (Arctic Shift and PullPush), including many that were later deleted or removed.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 420)
                    fetchControls
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .searchable(text: $query, prompt: "Search comment text")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if study != nil {
                    fetchControls
                }
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(study == nil)
            }
        }
        .task {
            if let cached = ResearchCache.load(Cached.self, from: cacheName) {
                fetched = cached.fetched
                study = CommentStudy(cached.comments)
            }
        }
        .onDisappear {
            task?.cancel()
        }
    }

    @ViewBuilder
    private var fetchControls: some View {
        if let progress {
            HStack {
                ArchiveScanIndicator(message: progress)
                Button("Stop", systemImage: "stop.fill") {
                    task?.cancel()
                }
            }
        } else {
            HStack {
                Picker("Archives", selection: $sources) {
                    ForEach(ArchiveSelection.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                Button(study == nil ? "Read Comment History" : "Refresh", systemImage: "arrow.down.circle", action: fetch)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private func results(_ study: CommentStudy) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                if let fetched {
                    Text("\(study.comments.count) archived comments, read \(fetched.formatted(.relative(presentation: .named))).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let coverage, coverage.holdings.count + coverage.failures.count > 1 {
                    ArchiveCoverageCard(
                        holdings: coverage.holdings,
                        unique: Dictionary(uniqueKeysWithValues: coverage.holdings.keys.map { ($0, coverage.unique(to: $0)) }),
                        failures: coverage.failures,
                        total: coverage.items.count
                    )
                }
                MetricGrid {
                    MetricTile(title: "Comments", value: study.comments.count.formatted(), detail: study.first.map { String(localized: "Since \($0.formatted(date: .abbreviated, time: .omitted))") }, systemImage: "text.bubble")
                    MetricTile(title: "Communities", value: study.communities.count.formatted(), systemImage: "person.3", tint: .blue)
                    MetricTile(title: "Replies", value: study.replyShare.formatted(.percent.precision(.fractionLength(0))), detail: String(localized: "Answer other comments rather than posts"), systemImage: "arrowshape.turn.up.left", tint: .purple)
                    MetricTile(title: "Average Length", value: Int(study.averageLength).formatted(), detail: String(localized: "Characters"), systemImage: "textformat.size", tint: .orange)
                    MetricTile(title: "Deleted or Removed", value: study.removedCount.formatted(), detail: String(localized: "Gone before the archive saw them"), systemImage: "trash", tint: .red)
                    if let median = study.medianScore {
                        MetricTile(title: "Median Score", value: median.formatted(), systemImage: "arrow.up", tint: .green)
                    }
                }

                if study.months.count > 1 {
                    InsightCard(title: "Comments per Month", systemImage: "chart.bar") {
                        Chart(study.months) { month in
                            BarMark(x: .value("Month", month.start, unit: .month), y: .value("Comments", month.count))
                                .foregroundStyle(Color.accentColor.gradient)
                        }
                        .frame(height: 160)
                    }
                }

                HStack(alignment: .top, spacing: Theme.cardSpacing) {
                    InsightCard(title: "Where", systemImage: "person.3") {
                        ForEach(study.communities.prefix(12)) { entry in
                            Button {
                                community = community == entry.name ? nil : entry.name
                            } label: {
                                HStack {
                                    Text("r/\(entry.name)")
                                        .fontWeight(community == entry.name ? .bold : .regular)
                                    Spacer()
                                    Text(entry.count, format: .number)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    InsightCard(title: "When (Your Time)", systemImage: "clock") {
                        Chart(Array(study.hours.enumerated()), id: \.offset) { hour, count in
                            BarMark(x: .value("Hour", hour), y: .value("Comments", count))
                                .foregroundStyle(Color.orange.gradient)
                        }
                        .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) }
                        .frame(height: 140)
                    }
                }

                if !study.keywords.isEmpty {
                    InsightCard(title: "Recurring Words", systemImage: "textformat") {
                        FlowLayout(spacing: 6) {
                            ForEach(study.keywords) { keyword in
                                Button("\(keyword.name) \(keyword.count)") {
                                    query = keyword.name
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if !study.busiestThreads.isEmpty {
                    InsightCard(title: "Threads They Kept Returning To", systemImage: "bubble.left.and.bubble.right") {
                        ForEach(study.busiestThreads.prefix(8)) { thread in
                            let sample = study.comments.first { $0.postID == thread.name }
                            HStack {
                                Text("\(thread.count) comments")
                                    .monospacedDigit()
                                    .frame(width: 110, alignment: .leading)
                                Text(sample.map { "r/\($0.subreddit)" } ?? "")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Copy Post ID", systemImage: "doc.on.doc") {
                                    Pasteboard.copy(thread.name)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .help("Paste into Thread Reader to see the whole conversation")
                                if let url = URL(string: "https://www.reddit.com/comments/\(thread.name)/") {
                                    Button("Open", systemImage: "safari") {
                                        openURL(url)
                                    }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }

                commentsCard
                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
    }

    private var commentsCard: some View {
        let shown = shown
        return InsightCard(title: community.map { "Comments in r/\($0) (\(shown.count))" } ?? "Comments (\(shown.count))", systemImage: "list.bullet") {
            if community != nil {
                Button("Show All Communities") {
                    community = nil
                }
            }
            ForEach(shown.prefix(200)) { comment in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("r/\(comment.subreddit)")
                            .bold()
                        Text(comment.created, format: .dateTime.year().month().day().hour().minute())
                            .foregroundStyle(.secondary)
                        if let score = comment.score {
                            Label("\(score)", systemImage: "arrow.up")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = comment.permalink {
                            Button("Open", systemImage: "safari") {
                                openURL(url)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                    }
                    .font(.caption)
                    Text(comment.body)
                        .font(.callout)
                        .foregroundStyle(comment.isRemovedText ? .secondary : .primary)
                        .textSelection(.enabled)
                        .lineLimit(8)
                }
                .padding(.vertical, 4)
                Divider()
            }
            if shown.count > 200 {
                Text("…and \(shown.count - 200) more. Search or save the CSV to see them all.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fetch() {
        let username = username
        let cacheName = cacheName
        progress = String(localized: "Contacting archives…")
        task = Task {
            do {
                let merged = await RedditArchives.comments(byAuthor: username, from: sources.sources, limit: 10_000) { message in
                    await MainActor.run {
                        progress = message
                    }
                }
                try Task.checkCancellation()
                let comments = merged.items
                if comments.isEmpty, let failure = merged.failures.values.first {
                    session.errorMessage = failure
                    progress = nil
                    return
                }
                coverage = merged
                let now = Date.now
                ResearchCache.save(Cached(fetched: now, comments: comments), to: cacheName)
                fetched = now
                withAnimation(Theme.animation) {
                    study = CommentStudy(comments)
                }
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let study, let folder = session.jobFolder else { return }
        let file = folder.appending(path: "Comments - u-\(username).csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try study.csv().write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
