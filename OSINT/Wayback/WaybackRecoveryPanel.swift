import Charts
import SwiftUI

/// Looks every link up across several web archives at once — the Wayback Machine, the UK Web
/// Archive, Arquivo.pt, Common Crawl, and the Memento aggregator — shows who kept what and
/// when, and recovers lost media from whichever archive still has it.
struct WaybackRecoveryPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @AppStorage("webArchivesChosen") private var chosenStorage = "wayback,ukWebArchive,memento"
    @State private var results: [PostLink.ID: LinkArchiveResult] = [:]
    @State private var savedIDs = Set<PostLink.ID>()
    @State private var onlyMissing = true
    @State private var progress: (done: Int, total: Int)?
    @State private var recovering = Set<PostLink.ID>()
    @State private var recovered: [PostLink.ID: URL] = [:]
    @State private var task: Task<Void, Never>?

    private var chosen: [WebArchive] {
        let names = Set(chosenStorage.split(separator: ",").map(String.init))
        return WebArchive.allCases.filter { names.contains($0.rawValue) }
    }

    private var candidates: [PostLink] {
        session.links.filter { !onlyMissing || !savedIDs.contains($0.id) }
    }

    private var checked: [LinkArchiveResult] {
        candidates.compactMap { results[$0.id] }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                archivesCard
                controls
                if !checked.isEmpty {
                    MetricGrid {
                        MetricTile(title: "Checked", value: checked.count.formatted(), systemImage: "magnifyingglass")
                        MetricTile(title: "Archived Somewhere", value: checked.count { !$0.captures.isEmpty }.formatted(), systemImage: "building.columns", tint: .blue)
                        MetricTile(title: "In No Archive", value: checked.count { $0.captures.isEmpty && $0.failures.isEmpty }.formatted(), systemImage: "questionmark.folder", tint: .orange)
                        MetricTile(title: "Recovered", value: recovered.count.formatted(), systemImage: "arrow.down.doc", tint: .green)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    coverageChart
                    timelineCard
                    listCard
                }
            }
            .padding()
            .animation(.spring(duration: 0.5, bounce: 0.2), value: checked.count)
        }
        .task {
            savedIDs = Set(session.savedFilesByLink().filter { !$0.value.isEmpty }.keys)
        }
        .onDisappear {
            task?.cancel()
        }
    }

    // MARK: - Choosing archives

    private var archivesCard: some View {
        InsightCard(title: "Archives to Search", systemImage: "square.stack.3d.up") {
            Text("Each archive kept different pages at different times. Searching several finds copies one alone would miss.")
                .font(.callout)
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(WebArchive.allCases) { archive in
                    let isOn = chosen.contains(archive)
                    Button {
                        toggle(archive)
                    } label: {
                        Label(archive.title, systemImage: archive.systemImage)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(isOn ? .white : .primary)
                            .background(isOn ? AnyShapeStyle(archive.tint.gradient) : AnyShapeStyle(.quaternary), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .help(Text(archive.detail))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: isOn)
                }
            }
        }
    }

    private func toggle(_ archive: WebArchive) {
        var names = Set(chosen.map(\.rawValue))
        if names.contains(archive.rawValue) { names.remove(archive.rawValue) } else { names.insert(archive.rawValue) }
        chosenStorage = WebArchive.allCases.map(\.rawValue).filter(names.contains).joined(separator: ",")
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Toggle("Only links without a download", isOn: $onlyMissing)
                .fixedSize()
            Spacer()
            if let progress {
                ArchiveScanIndicator(message: String(localized: "\(progress.done) of \(progress.total) links"), tint: .blue)
                Button("Stop", systemImage: "stop.fill") { task?.cancel() }
            } else {
                Button("Search \(chosen.count) Archives", systemImage: "magnifyingglass", action: lookUp)
                    .buttonStyle(.glassProminent)
                    .disabled(candidates.isEmpty || chosen.isEmpty)
                Button("Recover All Found", systemImage: "arrow.down.doc", action: recoverAll)
                    .disabled(!checked.contains { $0.best != nil && recovered[$0.linkID] == nil })
            }
        }
    }

    // MARK: - Results

    private var coverageChart: some View {
        let rows = WebArchive.allCases.filter { archive in checked.contains { $0.checked.contains(archive) } }.map { archive in
            (archive: archive, links: checked.count { $0.count(in: archive) > 0 }, failed: checked.count { $0.failures[archive] != nil })
        }
        return InsightCard(title: "Which Archives Had Copies", systemImage: "chart.bar.xaxis") {
            Chart(rows, id: \.archive) { row in
                BarMark(x: .value("Links", row.links), y: .value("Archive", row.archive.title))
                    .foregroundStyle(row.archive.tint.gradient)
                    .annotation(position: .trailing) {
                        Text(row.failed > 0 ? "\(row.links) · \(row.failed) unanswered" : "\(row.links)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
            }
            .frame(height: Double(rows.count) * 34 + 20)
            let holders = Dictionary(grouping: checked.flatMap(\.holders), by: \.name).mapValues { $0.reduce(0) { $0 + $1.count } }
            if !holders.isEmpty {
                Text("Through Memento: \(holders.sorted { $0.value > $1.value }.prefix(8).map { "\($0.key) (\($0.value))" }.joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var timelineCard: some View {
        var points: [String: [WebArchive: Int]] = [:]
        for result in checked {
            for capture in result.captures {
                if let date = capture.date {
                    points[String(Calendar.current.component(.year, from: date)), default: [:]][capture.archive, default: 0] += 1
                }
            }
        }
        let rows = points.flatMap { year, archives in archives.map { (year: year, archive: $0.key, count: $0.value) } }.sorted { $0.year < $1.year }
        return InsightCard(title: "When They Were Saved", systemImage: "calendar") {
            if rows.isEmpty {
                Text("No copies found yet.")
                    .foregroundStyle(.secondary)
            } else {
                Chart(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    BarMark(x: .value("Year", row.year), y: .value("Copies", row.count))
                        .foregroundStyle(by: .value("Archive", row.archive.title))
                }
                .chartForegroundStyleScale(domain: WebArchive.allCases.map(\.title), range: WebArchive.allCases.map(\.tint))
                .frame(height: 160)
            }
        }
    }

    private var listCard: some View {
        InsightCard(title: "Links", systemImage: "list.bullet") {
            ForEach(candidates.filter { results[$0.id] != nil }.prefix(300)) { link in
                if let result = results[link.id] {
                    row(link, result)
                        .transition(.asymmetric(insertion: .move(edge: .leading).combined(with: .opacity), removal: .opacity))
                    Divider()
                }
            }
        }
    }

    private func row(_ link: PostLink, _ result: LinkArchiveResult) -> some View {
        HStack(spacing: 10) {
            Image(systemName: result.captures.isEmpty ? "xmark.circle" : "building.columns.fill")
                .foregroundStyle(result.captures.isEmpty ? Color.secondary : Color.blue)
                .symbolEffect(.bounce, value: result.captures.count)
            VStack(alignment: .leading, spacing: 4) {
                Text(link.displayTitle)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    ForEach(WebArchive.allCases.filter { result.checked.contains($0) }) { archive in
                        let count = result.count(in: archive)
                        Label("\(count)", systemImage: result.failures[archive] != nil ? "exclamationmark.triangle" : archive.systemImage)
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .foregroundStyle(count > 0 ? .white : .secondary)
                            .background(count > 0 ? AnyShapeStyle(archive.tint) : AnyShapeStyle(.quaternary), in: .capsule)
                            .help(Text(result.failures[archive] ?? "\(archive.title): \(count) copies"))
                    }
                    if let first = result.first, let last = result.last {
                        Text("\(first.formatted(date: .abbreviated, time: .omitted)) – \(last.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if let file = recovered[link.id] {
                Button("Show", systemImage: "eye") {
                    session.preview(file, among: Array(recovered.values))
                }
                .foregroundStyle(.green)
                .transition(.scale.combined(with: .opacity))
            } else if recovering.contains(link.id) {
                ProgressView()
                    .controlSize(.small)
            } else if let best = result.best {
                Button("Recover", systemImage: "arrow.down.doc") {
                    recover(link, best)
                }
                .help("From \(best.holder ?? best.archive.title), \(best.date?.formatted(date: .abbreviated, time: .omitted) ?? "")")
            }
            if !result.captures.isEmpty {
                Menu("View", systemImage: "safari") {
                    ForEach(WebArchive.allCases) { archive in
                        if let latest = result.captures.filter({ $0.archive == archive }).max(by: { $0.timestamp < $1.timestamp }), let viewer = latest.viewerURL {
                            Button("\(archive.title) · \(latest.date?.formatted(date: .abbreviated, time: .omitted) ?? "")") { openURL(viewer) }
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .fixedSize()
            }
        }
        .buttonStyle(.borderless)
        .animation(.spring(duration: 0.4, bounce: 0.3), value: recovered[link.id] != nil)
    }

    // MARK: - Actions

    private func lookUp() {
        let links = candidates
        let archives = chosen
        results = [:]
        progress = (0, links.count)
        task = Task {
            await MultiArchiveLookup.lookUp(links, in: archives) { result, done, total in
                await MainActor.run {
                    withAnimation(.spring(duration: 0.4)) {
                        results[result.linkID] = result
                    }
                    progress = (done, total)
                }
            }
            progress = nil
        }
    }

    private func recover(_ link: PostLink, _ capture: ArchiveCapture) {
        guard let folder = session.jobFolder else { return }
        recovering.insert(link.id)
        let prefix = FolderNaming.filePrefix(for: link)
        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                recovered[link.id] = try await MultiArchiveLookup.recover(capture, prefix: prefix, into: folder)
            } catch {
                session.errorMessage = error.localizedDescription
            }
            recovering.remove(link.id)
        }
    }

    private func recoverAll() {
        guard let folder = session.jobFolder else { return }
        let jobs = candidates.compactMap { link -> (PostLink, ArchiveCapture)? in
            guard recovered[link.id] == nil, let best = results[link.id]?.best else { return nil }
            return (link, best)
        }
        progress = (0, jobs.count)
        task = Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (offset, job) in jobs.enumerated() {
                if Task.isCancelled { break }
                recovering.insert(job.0.id)
                if let file = try? await MultiArchiveLookup.recover(job.1, prefix: FolderNaming.filePrefix(for: job.0), into: folder) {
                    recovered[job.0.id] = file
                }
                recovering.remove(job.0.id)
                progress = (offset + 1, jobs.count)
                try? await Task.sleep(for: .milliseconds(500))
            }
            progress = nil
        }
    }
}
