import Charts
import SwiftUI

/// Checks whether each link's media is still online, by host, and highlights media that's gone
/// from the web but safe in the downloads.
struct LinkHealthPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var results: [PostLink.ID: LinkHealth] = [:]
    @State private var progress: (done: Int, total: Int)?
    @State private var filter: LinkHealthStatus?
    @State private var task: Task<Void, Never>?
    @State private var preserved = Set<PostLink.ID>()
    @State private var saved: URL?

    private var links: [PostLink] { session.links }

    private var ordered: [LinkHealth] {
        links.compactMap { results[$0.id] }.filter { filter == nil || $0.status == filter }
    }

    private func count(_ status: LinkHealthStatus) -> Int {
        results.values.count { $0.status == status }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                controls

                if !results.isEmpty {
                    MetricGrid {
                        ForEach(LinkHealthStatus.allCases) { status in
                            Button {
                                filter = filter == status ? nil : status
                            } label: {
                                MetricTile(title: LocalizedStringKey(String(localized: status.title)), value: count(status).formatted(), systemImage: status.systemImage, tint: status.tint)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: Theme.cardRadius)
                                            .strokeBorder(status.tint, lineWidth: filter == status ? 2 : 0)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                        MetricTile(title: "Gone but Saved", value: goneButSaved.formatted(), detail: String(localized: "Deleted online, kept in your downloads"), systemImage: "archivebox.fill", tint: .teal)
                    }

                    hostChart
                    resultsList
                }
            }
            .padding()
            .animation(Theme.animation, value: filter)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(results.isEmpty || progress != nil)
            }
        }
        .task {
            preserved = Set(session.savedFilesByLink().filter { !$0.value.isEmpty }.keys)
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var goneButSaved: Int {
        results.values.count { $0.status == .gone && preserved.contains($0.linkID) }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if progress == nil {
                Button(results.isEmpty ? "Check \(links.count) Links" : "Check Again", systemImage: "stethoscope", action: run)
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(links.isEmpty)
            } else {
                Button("Stop", systemImage: "stop.fill") {
                    task?.cancel()
                }
                .controlSize(.large)
            }
            if let progress {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    .frame(maxWidth: 260)
                Text("\(progress.done) of \(progress.total)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if results.isEmpty {
                Text("Asks each site whether the media is still there. Nothing is downloaded.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var hostChart: some View {
        let rows = Dictionary(grouping: results.values) { $0.host }
            .flatMap { host, checks in
                Dictionary(grouping: checks, by: \.status).map { (host: host, status: $0.key, count: $0.value.count) }
            }
        let hosts = Dictionary(grouping: rows, by: \.host).mapValues { $0.reduce(0) { $0 + $1.count } }
        let topHosts = hosts.sorted { $0.value > $1.value }.prefix(10).map(\.key)
        return InsightCard(title: "By Site", systemImage: "server.rack") {
            let shownRows = rows.filter { topHosts.contains($0.host) }
            Chart(shownRows.indices, id: \.self) { index in
                let row = shownRows[index]
                BarMark(x: .value("Links", row.count), y: .value("Site", row.host))
                    .foregroundStyle(by: .value("Status", String(localized: row.status.title)))
            }
            .chartForegroundStyleScale(
                domain: LinkHealthStatus.allCases.map { String(localized: $0.title) },
                range: LinkHealthStatus.allCases.map(\.tint)
            )
            .chartYScale(domain: topHosts)
            .frame(height: Double(topHosts.count) * 30 + 40)
        }
    }

    private var resultsList: some View {
        InsightCard(title: filter.map { "\(String(localized: $0.title)) Links" } ?? "All Links", systemImage: "list.bullet") {
            let shown = ordered
            ForEach(shown.prefix(300)) { result in
                let link = links.first { $0.id == result.linkID }
                HStack(spacing: 10) {
                    Image(systemName: result.status.systemImage)
                        .foregroundStyle(result.status.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link?.displayTitle ?? result.url.absoluteString)
                            .lineLimit(1)
                        Text(result.url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    if preserved.contains(result.linkID) {
                        Image(systemName: "archivebox.fill")
                            .foregroundStyle(.teal)
                            .help("Saved in your downloads")
                    }
                    if let bytes = result.bytes {
                        Text(bytes.formatted(.byteCount(style: .file)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(result.statusCode.map(String.init) ?? "—")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
                .contextMenu {
                    Button("Open Link", systemImage: "safari") {
                        openURL(result.url)
                    }
                    Button("Copy Link", systemImage: "link") {
                        Pasteboard.copy(result.url.absoluteString)
                    }
                    if let link, session.hasSavedFiles(link) {
                        Button("Show Saved Copy", systemImage: "eye") {
                            _ = session.preview(link)
                        }
                    }
                }
            }
            if shown.count > 300 {
                Text("…and \(shown.count - 300) more. Save the CSV to see them all.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func run() {
        let links = links
        results = [:]
        filter = nil
        saved = nil
        progress = (0, links.count)
        task = Task {
            _ = await LinkHealthChecker.check(links) { result, done, total in
                await MainActor.run {
                    results[result.linkID] = result
                    progress = (done, total)
                }
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.jobFolder else { return }
        let titles = Dictionary(uniqueKeysWithValues: links.map { ($0.id, $0.displayTitle) })
        let file = folder.appending(path: "Link Health.csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try LinkHealthChecker.csv(ordered, titles: titles, preserved: preserved).write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
