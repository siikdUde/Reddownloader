import Charts
import SwiftUI

/// Full-text search of Reddit's archive: post titles and comment text, narrowed by subreddit,
/// author, and dates, including posts and comments that were later deleted. Each search is
/// written to the Research Log so the trail can be repeated.
struct ArchiveSearchPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    private enum Scope: String, CaseIterable, Identifiable {
        case posts, comments, both
        var id: Self { self }
        var title: LocalizedStringResource {
            switch self {
            case .posts: "Post Titles"
            case .comments: "Comments"
            case .both: "Both"
            }
        }
    }

    /// One result, post or comment.
    private struct Hit: Identifiable {
        let id: String
        let isComment: Bool
        let author: String
        let subreddit: String
        let date: Date
        let text: String
        let removedBy: String?
        let url: URL?
    }

    @State private var text = ""
    @State private var scope = Scope.both
    @State private var subreddit = ""
    @State private var author = ""
    @State private var limitsDates = false
    @State private var from = Calendar.current.date(byAdding: .month, value: -6, to: .now) ?? .now
    @State private var to = Date.now
    @State private var limit = 500
    @State private var sources = ArchiveSelection.all
    @State private var failures: [RedditArchiveSource: String] = [:]
    @State private var hits: [Hit] = []
    @State private var progress: String?
    @State private var task: Task<Void, Never>?
    @State private var log = ResearchLog()
    @State private var saved: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                form
                ForEach(failures.sorted { $0.key.rawValue < $1.key.rawValue }, id: \.key) { source, failure in
                    Label("\(source.title): \(failure)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                if !hits.isEmpty {
                    summary
                    resultsCard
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
                    .disabled(hits.isEmpty)
            }
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var form: some View {
        InsightCard(title: "Search the Archive", systemImage: "magnifyingglass") {
            TextField("Words to find", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(run)
            Picker("Archives", selection: $sources) {
                ForEach(ArchiveSelection.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("Search in", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                TextField("Subreddit (optional)", text: $subreddit)
                TextField("Author (optional)", text: $author)
            }
            .textFieldStyle(.roundedBorder)
            Toggle("Between dates", isOn: $limitsDates)
            if limitsDates {
                HStack {
                    DatePicker("From", selection: $from, displayedComponents: .date)
                    DatePicker("To", selection: $to, displayedComponents: .date)
                }
            }
            HStack {
                Picker("Up to", selection: $limit) {
                    Text("200 results").tag(200)
                    Text("500 results").tag(500)
                    Text("2,000 results").tag(2000)
                }
                .fixedSize()
                Spacer()
                if let progress {
                    ArchiveScanIndicator(message: progress)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Search", systemImage: "magnifyingglass", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(!canSearch)
                }
            }
            Text("A subreddit or author is required alongside words, so searches stay small for this free service.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var canSearch: Bool {
        let hasFilter = !subreddit.trimmingCharacters(in: .whitespaces).isEmpty || !author.trimmingCharacters(in: .whitespaces).isEmpty
        return hasFilter
    }

    private var summary: some View {
        let months = Dictionary(grouping: hits) { Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .map { (month: $0.key, count: $0.value.count) }
            .sorted { $0.month < $1.month }
        let authors = Dictionary(grouping: hits, by: \.author).map { (name: $0.key, count: $0.value.count) }.sorted { $0.count > $1.count }
        let communities = Dictionary(grouping: hits, by: \.subreddit).map { (name: $0.key, count: $0.value.count) }.sorted { $0.count > $1.count }
        return VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            MetricGrid {
                MetricTile(title: "Results", value: hits.count.formatted(), systemImage: "list.bullet")
                MetricTile(title: "Authors", value: authors.count.formatted(), systemImage: "person.3", tint: .blue)
                MetricTile(title: "Removed or Deleted", value: hits.count { $0.removedBy != nil || $0.text == "[removed]" || $0.text == "[deleted]" }.formatted(), systemImage: "trash", tint: .red)
            }
            if months.count > 1 {
                InsightCard(title: "Over Time", systemImage: "chart.bar") {
                    Chart(months, id: \.month) { month in
                        BarMark(x: .value("Month", month.month, unit: .month), y: .value("Results", month.count))
                            .foregroundStyle(Color.accentColor.gradient)
                    }
                    .frame(height: 140)
                }
            }
            HStack(alignment: .top, spacing: Theme.cardSpacing) {
                InsightCard(title: "Top Authors", systemImage: "person") {
                    ForEach(authors.prefix(8), id: \.name) { entry in
                        LabeledContent("u/\(entry.name)", value: entry.count.formatted())
                    }
                }
                InsightCard(title: "Top Communities", systemImage: "person.3") {
                    ForEach(communities.prefix(8), id: \.name) { entry in
                        LabeledContent("r/\(entry.name)", value: entry.count.formatted())
                    }
                }
            }
        }
    }

    private var resultsCard: some View {
        InsightCard(title: "Results", systemImage: "text.magnifyingglass") {
            ForEach(hits.prefix(300)) { hit in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: hit.isComment ? "text.bubble" : "doc.richtext")
                            .foregroundStyle(.tint)
                        Text("u/\(hit.author) in r/\(hit.subreddit)")
                            .bold()
                        Text(hit.date, format: .dateTime.year().month().day().hour().minute())
                            .foregroundStyle(.secondary)
                        if let removedBy = hit.removedBy {
                            Text(removedBy.replacing("_", with: " "))
                                .foregroundStyle(.red)
                        }
                        Spacer()
                        Menu("Actions", systemImage: "ellipsis.circle") {
                            if let url = hit.url {
                                Button("Open on Reddit", systemImage: "safari") { openURL(url) }
                            }
                            Button("Open Author in App", systemImage: "person.crop.circle") {
                                session.openProfiles(hit.author)
                                dismiss()
                            }
                            Button("Copy Text", systemImage: "doc.on.doc") { Pasteboard.copy(hit.text) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .fixedSize()
                    }
                    .font(.caption)
                    Text(hit.text)
                        .font(.callout)
                        .lineLimit(6)
                        .textSelection(.enabled)
                }
                Divider()
            }
        }
    }

    // MARK: - Actions

    private func run() {
        guard canSearch else { return }
        var query: [URLQueryItem] = []
        let subreddit = subreddit.trimmingCharacters(in: .whitespaces).replacing("r/", with: "")
        let author = author.trimmingCharacters(in: .whitespaces).replacing("u/", with: "")
        if !subreddit.isEmpty { query.append(URLQueryItem(name: "subreddit", value: subreddit)) }
        if !author.isEmpty { query.append(URLQueryItem(name: "author", value: author)) }
        if limitsDates {
            query.append(URLQueryItem(name: "after", value: String(Int(Calendar.current.startOfDay(for: from).timeIntervalSince1970))))
            // `before` is exclusive, so the end date's whole day is included.
            query.append(URLQueryItem(name: "before", value: String(Int(Calendar.current.startOfDay(for: to).addingTimeInterval(86_400).timeIntervalSince1970))))
        }
        let words = text.trimmingCharacters(in: .whitespaces)
        let scope = scope
        let limit = limit
        hits = []
        failures = [:]
        saved = nil
        progress = String(localized: "Searching…")
        task = Task {
            do {
                var found: [Hit] = []
                try Task.checkCancellation()
                if scope != .comments {
                    let postQuery = words.isEmpty ? query : query + [URLQueryItem(name: "title", value: words)]
                    let merged = await RedditArchives.posts(matching: postQuery, from: sources.sources, limit: limit) { message in
                        await MainActor.run { progress = String(localized: "Posts · \(message)") }
                    }
                    failures.merge(merged.failures) { $1 }
                    found += merged.items.map { Hit(id: "p" + $0.id, isComment: false, author: $0.author, subreddit: $0.subreddit, date: $0.created, text: $0.title, removedBy: $0.removedBy, url: $0.permalink) }
                }
                if scope != .posts {
                    let commentQuery = words.isEmpty ? query : query + [URLQueryItem(name: "body", value: words)]
                    let merged = await RedditArchives.comments(matching: commentQuery, from: sources.sources, limit: limit) { message in
                        await MainActor.run { progress = String(localized: "Comments · \(message)") }
                    }
                    failures.merge(merged.failures) { $1 }
                    found += merged.items.map { Hit(id: "c" + $0.id, isComment: true, author: $0.author, subreddit: $0.subreddit, date: $0.created, text: $0.body, removedBy: nil, url: $0.permalink) }
                }
                // A stopped search keeps nothing, rather than logging half a result.
                try Task.checkCancellation()
                hits = found.sorted { $0.date > $1.date }
                log.add(ResearchEntry(
                    kind: .query,
                    title: String(localized: "Archive search: “\(words)”"),
                    body: String(localized: "\(String(localized: scope.title)); subreddit \(subreddit.isEmpty ? "any" : subreddit); author \(author.isEmpty ? "any" : author)\(limitsDates ? "; \(from.formatted(date: .abbreviated, time: .omitted)) – \(to.formatted(date: .abbreviated, time: .omitted))" : ""). \(found.count) results."),
                    account: author.isEmpty ? nil : author
                ))
            } catch {
                // Only cancellation can end the search early; archive failures are listed instead.
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.outputFolder else { return }
        let format = Date.ISO8601FormatStyle()
        var lines = ["type,created_utc,author,subreddit,removed_by,url,text"]
        for hit in hits {
            lines.append([hit.isComment ? "comment" : "post", format.format(hit.date), hit.author, hit.subreddit, hit.removedBy ?? "", hit.url?.absoluteString ?? "", hit.text]
                .map(ResearchCache.csvField).joined(separator: ","))
        }
        let file = folder.appending(path: "Archive Search \(FolderNaming.sanitize(text.isEmpty ? "all" : text)) \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
