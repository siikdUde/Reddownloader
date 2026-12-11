import Charts
import SwiftUI

/// The outside websites a user points people to, gathered from their posts, archived comments,
/// and text in their images, with public registration records. Brand-new domains and domains
/// sharing name servers are flagged, a common pattern in spam and influence campaigns.
struct DomainIntelPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var mentions: [DomainMention] = []
    @State private var records: [String: DomainRecord] = [:]
    @State private var selected: DomainMention.ID?
    @State private var progress: (done: Int, total: Int)?
    @State private var task: Task<Void, Never>?
    @State private var usesComments = false
    @State private var saved: URL?

    private static let cacheName = "rdap.json"

    /// Name servers used by more than one of the user's domains, which often means one operator.
    private var sharedNameservers: [String: [String]] {
        var byServer: [String: [String]] = [:]
        for record in records.values where mentions.contains(where: { $0.domain == record.domain }) {
            for server in record.nameservers {
                byServer[server, default: []].append(record.domain)
            }
        }
        // Big shared hosts like Cloudflare say little, so only small groups count.
        return byServer.filter { $0.value.count > 1 && $0.value.count <= 8 }
    }

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: 320)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    summary
                    if let mention = mentions.first(where: { $0.id == selected }) {
                        detail(mention)
                    }
                }
                .padding()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if let progress {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .frame(width: 120)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Look Up Registrations", systemImage: "building.2", action: lookUpAll)
                        .disabled(mentions.isEmpty)
                }
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(mentions.isEmpty)
            }
        }
        .task {
            records = ResearchCache.load([String: DomainRecord].self, from: Self.cacheName) ?? [:]
            gather()
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var list: some View {
        List(mentions, selection: $selected) { mention in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mention.domain)
                        .lineLimit(1)
                    Text(mention.sources.map(\.rawValue).sorted().joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if records[mention.domain]?.isYoung == true {
                    Image(systemName: "sparkle")
                        .foregroundStyle(.orange)
                        .help("Registered less than a year ago")
                }
                Text(mention.count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .tag(mention.id)
        }
        .overlay {
            if mentions.isEmpty {
                ContentUnavailableView("No Outside Links", systemImage: "globe", description: Text("This user hasn’t linked to any sites beyond Reddit and image hosts."))
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            Toggle("Include links from archived comments (read them in Comment Explorer first)", isOn: $usesComments)
                .onChange(of: usesComments) { gather() }
            MetricGrid {
                MetricTile(title: "Domains", value: mentions.count.formatted(), systemImage: "globe")
                MetricTile(title: "Links", value: mentions.reduce(0) { $0 + $1.count }.formatted(), systemImage: "link", tint: .blue)
                MetricTile(title: "Less Than a Year Old", value: mentions.count { records[$0.domain]?.isYoung == true }.formatted(), systemImage: "sparkle", tint: .orange)
                MetricTile(title: "Shared Name Servers", value: sharedNameservers.count.formatted(), detail: String(localized: "Domains likely run by the same operator"), systemImage: "server.rack", tint: .purple)
            }
            if !mentions.isEmpty {
                InsightCard(title: "Most Linked", systemImage: "chart.bar") {
                    let top = Array(mentions.prefix(12))
                    Chart(top) { mention in
                        BarMark(x: .value("Links", mention.count), y: .value("Domain", mention.domain))
                            .foregroundStyle(records[mention.domain]?.isYoung == true ? Color.orange.gradient : Color.accentColor.gradient)
                    }
                    .chartYScale(domain: top.map(\.domain))
                    .frame(height: Double(top.count) * 26 + 20)
                }
            }
            if !sharedNameservers.isEmpty {
                InsightCard(title: "Domains Sharing Name Servers", systemImage: "server.rack") {
                    ForEach(sharedNameservers.sorted { $0.key < $1.key }, id: \.key) { server, domains in
                        VStack(alignment: .leading) {
                            Text(server)
                                .font(.callout.monospaced())
                            Text(domains.sorted().joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let saved {
                Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
    }

    private func detail(_ mention: DomainMention) -> some View {
        InsightCard(title: LocalizedStringKey(mention.domain), systemImage: "globe") {
            if let record = records[mention.domain] {
                if let error = record.error {
                    Text(error)
                        .foregroundStyle(.secondary)
                } else {
                    if let registered = record.registered {
                        LabeledContent("Registered") {
                            Text("\(registered.formatted(date: .long, time: .omitted)) (\(record.ageDays ?? 0) days ago)")
                                .foregroundStyle(record.isYoung ? .orange : .primary)
                        }
                    }
                    if let first = mention.first, let registered = record.registered {
                        let days = Int(first.timeIntervalSince(registered) / 86_400)
                        LabeledContent("First linked") {
                            Text("\(first.formatted(date: .abbreviated, time: .omitted)), \(days) days after registration")
                                .foregroundStyle(days < 90 ? .orange : .primary)
                        }
                    }
                    if let expires = record.expires {
                        LabeledContent("Expires", value: expires.formatted(date: .long, time: .omitted))
                    }
                    if let registrar = record.registrar {
                        LabeledContent("Registrar", value: registrar)
                    }
                    if !record.nameservers.isEmpty {
                        LabeledContent("Name servers", value: record.nameservers.joined(separator: ", "))
                    }
                    if !record.status.isEmpty {
                        LabeledContent("Status", value: record.status.joined(separator: ", "))
                    }
                }
            } else {
                Button("Look Up Registration", systemImage: "building.2") {
                    Task {
                        let record = await DomainIntel.lookUp(mention.domain)
                        records[mention.domain] = record
                        ResearchCache.save(records, to: Self.cacheName)
                    }
                }
            }
            Divider()
            Text("Links (\(mention.urls.count))")
                .font(.headline)
            ForEach(mention.urls.prefix(50), id: \.self) { url in
                Button(url.absoluteString) {
                    openURL(url)
                }
                .buttonStyle(.borderless)
                .lineLimit(1)
                .truncationMode(.middle)
            }
        }
    }

    // MARK: - Actions

    private func gather() {
        let links = session.links
        var comments: [ArchivedComment] = []
        if usesComments, let username = session.profile?.username {
            struct Cached: Codable { let comments: [ArchivedComment] }
            comments = ResearchCache.load(Cached.self, from: "comments-\(username.lowercased()).json")?.comments ?? []
        }
        var texts: [String] = []
        if let folder = session.jobFolder {
            struct Entry: Codable { let lines: [String] }
            let cache = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: folder.appending(path: TextScan.cacheName)))) ?? [:]
            texts = cache.values.map { $0.lines.joined(separator: " ") }
        }
        mentions = DomainIntel.mentions(links: links, comments: comments, imageTexts: texts)
        if selected == nil {
            selected = mentions.first?.id
        }
    }

    private func lookUpAll() {
        let domains = mentions.map(\.domain).filter { records[$0] == nil }
        progress = (0, domains.count)
        task = Task {
            for (offset, domain) in domains.enumerated() {
                if Task.isCancelled { break }
                records[domain] = await DomainIntel.lookUp(domain)
                progress = (offset + 1, domains.count)
                // RDAP servers rate-limit; one lookup a second stays well inside their limits.
                try? await Task.sleep(for: .seconds(1))
            }
            ResearchCache.save(records, to: Self.cacheName)
            progress = nil
        }
    }

    private func saveCSV() {
        guard let folder = session.jobFolder else { return }
        let format = Date.ISO8601FormatStyle()
        var lines = ["domain,links,sources,first_linked,registered,age_days,registrar,nameservers,young"]
        for mention in mentions {
            let record = records[mention.domain]
            lines.append([
                mention.domain, String(mention.count), mention.sources.map(\.rawValue).sorted().joined(separator: "; "),
                mention.first.map { format.format($0) } ?? "", record?.registered.map { format.format($0) } ?? "",
                record?.ageDays.map(String.init) ?? "", record?.registrar ?? "", record?.nameservers.joined(separator: " ") ?? "",
                record?.isYoung == true ? "yes" : ""
            ].map(ResearchCache.csvField).joined(separator: ","))
        }
        let file = folder.appending(path: "Domains.csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
