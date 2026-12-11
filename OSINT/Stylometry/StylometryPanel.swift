import Charts
import SwiftUI

/// Compares how accounts write — function words (Burrows' Delta), character patterns, and
/// punctuation quirks — to find accounts that may share an author. Works from archived comments,
/// fetching them for saved accounts that don't have any yet.
struct StylometryPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var withComments: [String] = []
    @State private var missing: [String] = []
    @State private var chosen = Set<String>()
    @State private var profiles: [StyleProfile] = []
    @State private var pairs: [StyleComparison] = []
    @State private var quirks: [String: [String]] = [:]
    @State private var status: String?
    @State private var task: Task<Void, Never>?
    @State private var saved: URL?

    var body: some View {
        HStack(spacing: 0) {
            accountList
                .frame(width: 250)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    if pairs.isEmpty {
                        ContentUnavailableView("Choose Accounts", systemImage: "signature", description: Text("Pick two or more accounts with comment histories, then Compare. About \(StyleProfile.minimumWords.formatted()) words each gives stable results."))
                    } else {
                        matrix
                        pairsCard
                        profilesCard
                    }
                    if let saved {
                        Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .padding()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let status {
                    ProgressView()
                        .controlSize(.small)
                    Text(status)
                        .font(.caption)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Compare \(chosen.count)", systemImage: "signature", action: compare)
                        .buttonStyle(.glassProminent)
                        .disabled(chosen.count < 2)
                }
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(pairs.isEmpty)
            }
        }
        .task {
            await reload()
            chosen = Set(withComments.prefix(12))
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var accountList: some View {
        List {
            Section("With Comments (\(withComments.count))") {
                ForEach(withComments, id: \.self) { user in
                    Toggle(isOn: Binding(
                        get: { chosen.contains(user) },
                        set: { if $0 { chosen.insert(user) } else { chosen.remove(user) } }
                    )) {
                        Text("u/\(user)")
                    }
                }
            }
            if !missing.isEmpty {
                Section("Saved, No Comments Yet (\(missing.count))") {
                    Button("Read All from Archive", systemImage: "arrow.down.circle", action: fetchMissing)
                        .disabled(status != nil)
                    ForEach(missing, id: \.self) { user in
                        Text("u/\(user)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var matrix: some View {
        let names = profiles.map(\.username)
        var cells: [(String, String, Double)] = []
        for pair in pairs {
            cells.append((pair.first, pair.second, pair.score))
            cells.append((pair.second, pair.first, pair.score))
        }
        return InsightCard(title: "Style Similarity", systemImage: "square.grid.3x3.fill") {
            Chart(cells.indices, id: \.self) { index in
                let cell = cells[index]
                RectangleMark(x: .value("A", "u/\(cell.0)"), y: .value("B", "u/\(cell.1)"))
                    .foregroundStyle(by: .value("Similarity", cell.2))
            }
            .chartForegroundStyleScale(range: Gradient(colors: [.blue.opacity(0.1), .yellow, .red]))
            .chartXScale(domain: names.map { "u/\($0)" })
            .chartYScale(domain: names.map { "u/\($0)" })
            .chartXAxis { AxisMarks { AxisValueLabel(orientation: .vertical) } }
            .frame(height: max(220, Double(names.count) * 26 + 80))
        }
    }

    private var pairsCard: some View {
        InsightCard(title: "Most Alike", systemImage: "person.2") {
            ForEach(pairs.prefix(15)) { pair in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("u/\(pair.first)  ↔  u/\(pair.second)")
                            .bold()
                        Spacer()
                        Text(pair.score, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                            .bold()
                        Text(pair.level.title)
                            .font(.caption)
                            .foregroundStyle(pair.level.tint)
                    }
                    Text("Delta \(pair.delta.formatted(.number.precision(.fractionLength(2)))) · letter patterns \(pair.trigramSimilarity.formatted(.percent.precision(.fractionLength(0)))) · habits \(pair.markerSimilarity.formatted(.percent.precision(.fractionLength(0))))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if !pair.sharedQuirks.isEmpty {
                        Text("Shared habits: \(pair.sharedQuirks.joined(separator: ", "))")
                            .font(.caption)
                    }
                }
                Divider()
            }
            Text("Delta below about 0.6 is unusual between strangers. Style evidence is suggestive, not conclusive: topic, era, and community norms also shape writing.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var profilesCard: some View {
        InsightCard(title: "Each Writer’s Habits", systemImage: "pencil.and.scribble") {
            ForEach(profiles) { profile in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("u/\(profile.username)")
                            .bold()
                        Text("\(profile.words.formatted()) words in \(profile.comments.formatted()) comments")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !profile.isReliable {
                            Label("Too little text", systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                    let list = quirks[profile.username] ?? []
                    Text(list.isEmpty ? String(localized: "No standout habits.") : list.prefix(6).joined(separator: " · "))
                        .font(.callout)
                        .foregroundStyle(list.isEmpty ? .secondary : .primary)
                }
                Divider()
            }
        }
    }

    // MARK: - Actions

    private func reload() async {
        withComments = ResearchData.usersWithComments()
        let saved = await SnapshotStore.all().map { $0.username.lowercased() }
        missing = saved.filter { !withComments.contains($0) }.sorted()
    }

    private func compare() {
        let users = chosen.sorted()
        status = String(localized: "Measuring styles…")
        task = Task {
            let built = await Task.detached {
                users.compactMap { user -> StyleProfile? in
                    guard let comments = ResearchData.comments(for: user) else { return nil }
                    return StyleProfile(username: user, texts: comments.filter { !$0.isRemovedText }.map(\.body))
                }
            }.value
            let result = await Task.detached { Stylometry.compare(built) }.value
            withAnimation(Theme.animation) {
                profiles = built
                pairs = result.pairs
                quirks = result.quirks
            }
            status = nil
        }
    }

    private func fetchMissing() {
        let users = missing
        task = Task {
            for (offset, user) in users.enumerated() {
                if Task.isCancelled { break }
                status = String(localized: "Reading u/\(user) (\(offset + 1) of \(users.count))…")
                if let comments = try? await ArchiveClient.comments(byAuthor: user, limit: 3_000, progress: { _ in }) {
                    ResearchData.saveComments(comments, for: user)
                }
            }
            await reload()
            status = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.outputFolder else { return }
        var lines = ["account_a,account_b,score,delta,trigram_similarity,marker_similarity,shared_habits"]
        for pair in pairs {
            lines.append([pair.first, pair.second, String(format: "%.3f", pair.score), String(format: "%.3f", pair.delta),
                          String(format: "%.3f", pair.trigramSimilarity), String(format: "%.3f", pair.markerSimilarity), pair.sharedQuirks.joined(separator: "; ")]
                .map(ResearchCache.csvField).joined(separator: ","))
        }
        let file = folder.appending(path: "Stylometry \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
