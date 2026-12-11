import SwiftUI

/// Checks where else a Reddit username is registered across code, social, creative, and gaming
/// sites, with account creation dates where a site shares them.
struct UsernameSweepPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @AppStorage(ToolPanel.usernameHandoffKey) private var handoff = ""
    @State private var username = ""
    @State private var includesVariants = false
    @State private var onlyFound = false
    @State private var results: [SweepResult] = []
    @State private var expected = 0
    @State private var task: Task<Void, Never>?
    @State private var log = ResearchLog()
    @State private var saved: URL?

    private var isRunning: Bool { task != nil }
    private var found: [SweepResult] { results.filter { $0.outcome == .found } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                form
                if !results.isEmpty {
                    MetricGrid {
                        MetricTile(title: "Found", value: found.count.formatted(), systemImage: "checkmark.circle", tint: .green)
                        MetricTile(title: "Not Found", value: results.count { $0.outcome == .notFound }.formatted(), systemImage: "xmark.circle", tint: .secondary)
                        MetricTile(title: "Unclear", value: results.count { if case .unclear = $0.outcome { true } else { false } }.formatted(), detail: String(localized: "Rate-limited or offline; worth a retry"), systemImage: "questionmark.circle", tint: .orange)
                        MetricTile(title: "Check by Hand", value: results.count { $0.outcome == .manual }.formatted(), detail: String(localized: "Sites that block automatic checks"), systemImage: "hand.point.up.left", tint: .blue)
                    }
                    Label("A matching name doesn’t mean the same person. Compare writing style (Stylometry Lab), active hours, creation dates, and links between profiles before treating accounts as linked.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Toggle("Only show found", isOn: $onlyFound)
                    ForEach(SweepPlatform.Category.allCases, id: \.self) { category in
                        let rows = results
                            .filter { $0.platform.category == category && (!onlyFound || $0.outcome == .found) }
                            .sorted { ($0.platform.name, $0.username) < ($1.platform.name, $1.username) }
                        if !rows.isEmpty {
                            InsightCard(title: LocalizedStringKey(String(localized: category.title)), systemImage: "square.grid.2x2") {
                                ForEach(rows) { row($0) }
                            }
                        }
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
                    .disabled(results.isEmpty || isRunning)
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
        }
    }

    private var form: some View {
        InsightCard(title: "Username", systemImage: "person.badge.key") {
            HStack {
                TextField("Username or Reddit profile link", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(run)
                if isRunning {
                    ProgressView(value: Double(results.count), total: Double(max(expected, 1)))
                        .frame(width: 120)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Sweep", systemImage: "dot.radiowaves.right", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(cleanedName == nil)
                }
            }
            Toggle("Also try common variations (without _ or -, without trailing numbers)", isOn: $includesVariants)
            Text("Checks \(SweepPlatform.all.count) sites. Each only sees a request for its own public profile page.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var cleanedName: String? {
        RedditProfileReader.username(from: username) ?? {
            let trimmed = username.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.contains(" ") ? nil : trimmed
        }()
    }

    private func row(_ result: SweepResult) -> some View {
        HStack {
            Image(systemName: icon(result.outcome))
                .foregroundStyle(tint(result.outcome))
            Text(result.platform.name)
            if result.username != cleanedName {
                Text(verbatim: "· \(result.username)")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let created = result.created {
                Text("Joined \(created.formatted(date: .abbreviated, time: .omitted))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(label(result.outcome))
                .font(.callout)
                .foregroundStyle(tint(result.outcome))
            if result.outcome != .invalid, let url = result.profileURL {
                Button("Open", systemImage: "safari") { openURL(url) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        }
    }

    private func icon(_ outcome: SweepResult.Outcome) -> String {
        switch outcome {
        case .found: "checkmark.circle.fill"
        case .notFound: "xmark.circle"
        case .unclear: "questionmark.circle"
        case .invalid: "nosign"
        case .manual: "hand.point.up.left"
        }
    }

    private func tint(_ outcome: SweepResult.Outcome) -> Color {
        switch outcome {
        case .found: .green
        case .unclear: .orange
        case .manual: .blue
        case .notFound, .invalid: .secondary
        }
    }

    private func label(_ outcome: SweepResult.Outcome) -> String {
        switch outcome {
        case .found: String(localized: "Found")
        case .notFound: String(localized: "Not found")
        case .unclear(let reason): reason
        case .invalid: String(localized: "Name not allowed")
        case .manual: String(localized: "Check by hand")
        }
    }

    private func run() {
        guard let name = cleanedName else { return }
        let names = includesVariants ? UsernameSweep.variants(of: name) : [name]
        results = []
        saved = nil
        expected = names.count * SweepPlatform.all.count
        task = Task {
            await UsernameSweep.sweep(usernames: names) { result in
                await MainActor.run {
                    withAnimation(Theme.animation) {
                        results.append(result)
                    }
                }
            }
            if !Task.isCancelled {
                log.add(ResearchEntry(
                    kind: .finding,
                    title: String(localized: "Username sweep: \(names.joined(separator: ", "))"),
                    body: String(localized: "Found on: \(found.map { "\($0.platform.name) (\($0.username))" }.joined(separator: ", ")). Same name doesn’t confirm the same person."),
                    account: name
                ))
            }
            task = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.outputFolder, let name = cleanedName else { return }
        let file = folder.appending(path: FolderNaming.sanitize("Username sweep \(name)") + " \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try UsernameSweep.csv(results).write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
