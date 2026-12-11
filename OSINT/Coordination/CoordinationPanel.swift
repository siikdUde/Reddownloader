import SwiftUI

/// Compares every account opened so far for signs of acting together: copy-pasted titles, posts
/// in the same place within minutes, and the same images. Linked accounts can be grouped into
/// a case.
struct CoordinationPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var settings = CoordinationAnalysis.Settings()
    @State private var analysis: CoordinationAnalysis?
    @State private var accountCount = 0
    @State private var progress: (message: String, fraction: Double)?
    @State private var expanded: CoordinationAnalysis.Pair.ID?
    @State private var task: Task<Void, Never>?
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                settingsCard
                if let analysis {
                    MetricGrid {
                        MetricTile(title: "Accounts", value: analysis.accounts.count.formatted(), systemImage: "person.3")
                        MetricTile(title: "Linked Pairs", value: analysis.pairs.count.formatted(), systemImage: "link", tint: .orange)
                        MetricTile(title: "Strong Links", value: analysis.pairs.count { $0.level == .high }.formatted(), systemImage: "exclamationmark.triangle.fill", tint: .red)
                        MetricTile(title: "Clusters", value: analysis.clusters.count.formatted(), detail: String(localized: "Groups linked by medium or strong signals"), systemImage: "circle.hexagongrid", tint: .purple)
                    }
                    if !analysis.clusters.isEmpty {
                        clustersCard(analysis)
                    }
                    pairsCard(analysis)
                }
                if let message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(analysis == nil)
            }
        }
        .task {
            accountCount = await SnapshotStore.all().count
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var settingsCard: some View {
        InsightCard(title: "Compare \(accountCount) Saved Accounts", systemImage: "point.3.connected.trianglepath.dotted") {
            Text("Every account you’ve opened is kept as a snapshot. This compares all of them at once. Signals are leads for a closer look, not proof: people in the same community naturally overlap.")
                .font(.callout)
                .foregroundStyle(.secondary)
            LabeledContent("In sync within") {
                Picker("In sync within", selection: $settings.syncWindowMinutes) {
                    ForEach([2.0, 5.0, 10.0, 30.0, 60.0], id: \.self) { Text("\(Int($0)) min").tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            LabeledContent("Same title within") {
                Picker("Same title within", selection: $settings.titleWindowHours) {
                    ForEach([6.0, 24.0, 72.0, 720.0, 1_000_000.0], id: \.self) { hours in
                        Text(hours >= 1_000_000 ? String(localized: "Any time") : hours >= 24 ? String(localized: "\(Int(hours / 24)) days") : String(localized: "\(Int(hours)) hours")).tag(hours)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            Toggle("Compare downloaded images", isOn: $settings.comparesImages)
            HStack {
                if let progress {
                    ProgressView(value: progress.fraction)
                        .frame(maxWidth: 220)
                    Text(progress.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Analyze", systemImage: "wand.and.stars", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(accountCount < 2)
                }
            }
        }
    }

    private func clustersCard(_ analysis: CoordinationAnalysis) -> some View {
        InsightCard(title: "Clusters", systemImage: "circle.hexagongrid") {
            ForEach(analysis.clusters, id: \.self) { cluster in
                HStack(alignment: .top) {
                    FlowLayout(spacing: 6) {
                        ForEach(cluster, id: \.self) { user in
                            Text("u/\(user)")
                                .font(.callout)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.purple.opacity(0.15), in: .capsule)
                        }
                    }
                    Spacer()
                    Button("Make Case", systemImage: "briefcase") {
                        _ = session.cases.create(named: String(localized: "Possible network: \(cluster.prefix(3).joined(separator: ", "))"), members: cluster)
                        message = String(localized: "Created a case with \(cluster.count) accounts")
                    }
                }
            }
        }
    }

    private func pairsCard(_ analysis: CoordinationAnalysis) -> some View {
        InsightCard(title: "Linked Pairs", systemImage: "link") {
            if analysis.pairs.isEmpty {
                Text("No meaningful links between these accounts.")
                    .foregroundStyle(.secondary)
            }
            ForEach(analysis.pairs.prefix(100)) { pair in
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        expanded = expanded == pair.id ? nil : pair.id
                    } label: {
                        HStack {
                            Image(systemName: expanded == pair.id ? "chevron.down" : "chevron.right")
                                .foregroundStyle(.secondary)
                            Text("u/\(pair.first)  ↔  u/\(pair.second)")
                                .bold()
                            Spacer()
                            signal(pair.titles.count, "doc.on.doc", "same titles")
                            signal(pair.synced.count, "clock.badge", "in sync")
                            signal(pair.images.count, "photo.on.rectangle", "same images")
                            Text(pair.level.title)
                                .font(.caption.bold())
                                .foregroundStyle(pair.level.tint)
                                .frame(width: 120, alignment: .trailing)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if expanded == pair.id {
                        evidence(pair)
                            .padding(.leading, 22)
                    }
                }
                Divider()
            }
        }
    }

    private func signal(_ count: Int, _ systemImage: String, _ help: LocalizedStringKey) -> some View {
        Label("\(count)", systemImage: systemImage)
            .font(.caption.monospacedDigit())
            .foregroundStyle(count > 0 ? .primary : .tertiary)
            .help(Text(help))
    }

    @ViewBuilder
    private func evidence(_ pair: CoordinationAnalysis.Pair) -> some View {
        if !pair.titles.isEmpty {
            Text("Same titles")
                .font(.subheadline.bold())
            ForEach(pair.titles.prefix(10), id: \.self) { shared in
                VStack(alignment: .leading) {
                    Text("“\(shared.title)”")
                    Text("\(shared.firstDate?.formatted(date: .abbreviated, time: .shortened) ?? "?") and \(shared.secondDate?.formatted(date: .abbreviated, time: .shortened) ?? "?")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        if !pair.synced.isEmpty {
            Text("Posted in the same place within \(Int(settings.syncWindowMinutes)) minutes")
                .font(.subheadline.bold())
            ForEach(pair.synced.prefix(10), id: \.self) { synced in
                Text("r/\(synced.subreddit) · \(synced.first.formatted(date: .abbreviated, time: .shortened)) · \(Int(abs(synced.second.timeIntervalSince(synced.first)) / 60)) min apart")
                    .font(.callout)
            }
        }
        if !pair.images.isEmpty {
            Text("Same images")
                .font(.subheadline.bold())
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(pair.images.prefix(12), id: \.self) { shared in
                        HStack(spacing: 2) {
                            LocalThumbnail(file: shared.first, maxPixelSize: 200)
                                .frame(width: 80, height: 80)
                                .clipShape(.rect(cornerRadius: 6))
                            LocalThumbnail(file: shared.second, maxPixelSize: 200)
                                .frame(width: 80, height: 80)
                                .clipShape(.rect(cornerRadius: 6))
                        }
                        .onTapGesture {
                            session.preview(shared.first, among: [shared.first, shared.second])
                        }
                    }
                }
            }
        }
        if pair.sharedCommunities > 0 {
            Text("Both active in \(pair.sharedCommunities) of the same subreddits.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Actions

    private func run() {
        let settings = settings
        let root = session.outputFolder
        let style = session.options.profileFolderStyle
        analysis = nil
        expanded = nil
        progress = (String(localized: "Loading snapshots"), 0)
        task = Task {
            let snapshots = await SnapshotStore.all()
            var folders: [String: URL] = [:]
            if let root {
                for snapshot in snapshots {
                    let folder = root.appending(path: FolderNaming.profileFolderName(for: snapshot.username, style: style), directoryHint: .isDirectory)
                    if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
                        folders[snapshot.username.lowercased()] = folder
                    }
                }
            }
            let result = await CoordinationAnalysis.run(snapshots: snapshots, imageFolders: folders, settings: settings) { message, fraction in
                await MainActor.run {
                    progress = (message, fraction)
                }
            }
            if !Task.isCancelled {
                withAnimation(Theme.animation) {
                    analysis = result
                }
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let analysis, let folder = session.outputFolder else { return }
        let file = folder.appending(path: "Coordination Analysis \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try analysis.csv().write(to: file, atomically: true, encoding: .utf8)
            message = String(localized: "Saved \(file.lastPathComponent)")
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
