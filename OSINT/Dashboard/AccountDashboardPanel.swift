import Charts
import SwiftUI

/// Every account opened so far side by side: activity, takedowns, pace, time zone, and how alike
/// their behavior is. Built from saved snapshots, so nothing is downloaded again.
struct AccountDashboardPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    nonisolated struct Row: Identifiable, Sendable {
        let username: String
        let posts: Int
        let comments: Int
        let first: Date?
        let last: Date?
        let activeDays: Int
        let takedownShare: Double
        let perWeek: Double
        let topCommunity: String
        let utcOffset: Int?
        let checked: Date
        var id: String { username }

        init(snapshot: ProfileSnapshot, signature: AccountSignature) {
            username = snapshot.username
            posts = snapshot.posts.count { !$0.isComment }
            comments = snapshot.posts.count(where: \.isComment)
            let dates = snapshot.posts.compactMap(\.created)
            first = dates.min()
            last = dates.max()
            activeDays = signature.days.count
            let gone = snapshot.posts.count { $0.visibility == PostVisibility.removed.rawValue || $0.visibility == PostVisibility.deleted.rawValue }
            takedownShare = snapshot.posts.isEmpty ? 0 : Double(gone) / Double(snapshot.posts.count)
            let recent = dates.count { $0 > snapshot.date.addingTimeInterval(-90 * 86_400) }
            perWeek = Double(recent) / (90 / 7)
            var tally: [String: Int] = [:]
            for post in snapshot.posts { tally[post.subreddit, default: 0] += 1 }
            topCommunity = tally.max { $0.value < $1.value }?.key ?? ""
            utcOffset = signature.estimatedOffset
            checked = snapshot.date
        }
    }

    @State private var rows: [Row] = []
    @State private var signatures: [AccountSignature] = []
    @State private var sortOrder = [KeyPathComparator(\Row.posts, order: .reverse)]
    @State private var selection = Set<Row.ID>()
    @State private var isLoading = true
    @State private var saved: URL?

    private var sorted: [Row] { rows.sorted(using: sortOrder) }

    private var compared: [AccountSignature] {
        let chosen = selection.isEmpty ? Set(sorted.prefix(10).map(\.username)) : selection
        // Signatures store usernames in lowercase.
        let names = Set(chosen.map { $0.lowercased() })
        return signatures.filter { names.contains($0.username) }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty {
                ContentUnavailableView("No Saved Accounts", systemImage: "person.3", description: Text("Accounts appear here after you open them."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                        MetricGrid {
                            MetricTile(title: "Accounts", value: rows.count.formatted(), systemImage: "person.3")
                            MetricTile(title: "Posts", value: rows.reduce(0) { $0 + $1.posts }.formatted(), systemImage: "doc.richtext", tint: .blue)
                            MetricTile(title: "Most Taken Down", value: rows.max { $0.takedownShare < $1.takedownShare }.map { "u/\($0.username)" } ?? "—", systemImage: "trash", tint: .red)
                            MetricTile(title: "Fastest Pace", value: rows.max { $0.perWeek < $1.perWeek }.map { "u/\($0.username)" } ?? "—", systemImage: "speedometer", tint: .orange)
                        }
                        table
                        activityChart
                        paceChart
                        InsightCard(title: "How Alike They Behave", systemImage: "square.grid.3x3.fill") {
                            Text(selection.isEmpty ? "The ten busiest accounts. Select rows in the table to compare others." : "The selected accounts.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            LikenessMatrix(signatures: compared)
                        }
                        if let saved {
                            Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    .padding()
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Open Selected", systemImage: "person.crop.circle") {
                    session.openProfiles(selection.joined(separator: "\n"))
                    dismiss()
                }
                .disabled(selection.isEmpty)
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(rows.isEmpty)
            }
        }
        .task {
            let snapshots = await SnapshotStore.all()
            let built = await Task.detached {
                snapshots.map { snapshot in
                    let signature = AccountSignature(snapshot: snapshot)
                    return (Row(snapshot: snapshot, signature: signature), signature)
                }
            }.value
            rows = built.map(\.0)
            signatures = built.map(\.1)
            isLoading = false
        }
    }

    private var table: some View {
        Table(sorted, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Account", value: \.username) { Text("u/\($0.username)") }
            TableColumn("Posts", value: \.posts) { Text($0.posts, format: .number).monospacedDigit() }
                .width(60)
            TableColumn("Comments", value: \.comments) { Text($0.comments, format: .number).monospacedDigit() }
                .width(75)
            TableColumn("Active Days", value: \.activeDays) { Text($0.activeDays, format: .number).monospacedDigit() }
                .width(80)
            TableColumn("Per Week", value: \.perWeek) { Text($0.perWeek, format: .number.precision(.fractionLength(1))).monospacedDigit() }
                .width(70)
            TableColumn("Taken Down", value: \.takedownShare) { row in
                Text(row.takedownShare, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(row.takedownShare > 0.2 ? .red : .primary)
            }
            .width(85)
            TableColumn("Top Community", value: \.topCommunity) { Text("r/\($0.topCommunity)") }
            TableColumn("Time Zone") { row in
                Text(row.utcOffset.map { $0 >= 0 ? "UTC+\($0)" : "UTC\($0)" } ?? "—")
            }
            .width(75)
            TableColumn("Last Post") { row in
                Text(row.last?.formatted(date: .numeric, time: .omitted) ?? "—")
            }
            .width(90)
        }
        .frame(minHeight: 280)
    }

    private var activityChart: some View {
        let shown = compared.prefix(8)
        let points = shown.flatMap { signature in
            signature.monthly.map { (user: signature.username, month: $0.key, count: $0.value) }
        }
        return InsightCard(title: "Activity Over Time", systemImage: "chart.xyaxis.line") {
            Chart(points.indices, id: \.self) { index in
                let point = points[index]
                LineMark(x: .value("Month", point.month, unit: .month), y: .value("Posts", point.count))
                    .foregroundStyle(by: .value("Account", "u/\(point.user)"))
                    .interpolationMethod(.monotone)
            }
            .frame(height: 220)
        }
    }

    private var paceChart: some View {
        InsightCard(title: "Pace and Takedowns", systemImage: "circle.dotted.and.circle") {
            Chart(rows) { row in
                PointMark(x: .value("Posts per week", row.perWeek), y: .value("Taken down", row.takedownShare))
                    .symbolSize(by: .value("Posts", row.posts))
                    .foregroundStyle(row.takedownShare > 0.2 ? Color.red : Color.accentColor)
                    .annotation(position: .top) {
                        Text("u/\(row.username)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            .chartYAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))) }
            .chartLegend(.hidden)
            .frame(height: 240)
            Text("Accounts in the upper right post often and lose much of it to removals, a common pattern for spam and ban-evading accounts.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func saveCSV() {
        guard let folder = session.outputFolder else { return }
        let format = Date.ISO8601FormatStyle()
        var lines = ["username,posts,comments,first_post,last_post,active_days,posts_per_week,takedown_share,top_community,utc_offset,snapshot_date"]
        for row in sorted {
            lines.append([
                row.username, String(row.posts), String(row.comments),
                row.first.map { format.format($0) } ?? "", row.last.map { format.format($0) } ?? "",
                String(row.activeDays), String(format: "%.2f", row.perWeek), String(format: "%.3f", row.takedownShare),
                row.topCommunity, row.utcOffset.map(String.init) ?? "", format.format(row.checked)
            ].map(ResearchCache.csvField).joined(separator: ","))
        }
        let file = folder.appending(path: "Account Dashboard \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
