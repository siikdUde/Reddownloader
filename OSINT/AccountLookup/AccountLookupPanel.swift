import Charts
import SwiftUI

/// Looks up any account without downloading it: Reddit's live record (karma, age, verified email,
/// moderator status, suspension) beside the archive's record of everything it wrote. Works even
/// when the profile is hidden, suspended, deleted, or shadowbanned, and the account is never told.
struct AccountLookupPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @AppStorage(ToolPanel.usernameHandoffKey) private var sweepHandoff = ""
    @State private var username = ""
    @State private var lookup: AccountLookup?
    @State private var progress: String?
    @State private var task: Task<Void, Never>?
    @State private var client = RedditLiveClient()
    @State private var log = ResearchLog()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                form
                if let lookup {
                    results(lookup)
                }
            }
            .padding()
        }
        .onDisappear {
            task?.cancel()
            client.close()
        }
    }

    private var form: some View {
        InsightCard(title: "Account", systemImage: "person.text.rectangle") {
            HStack {
                TextField("Username or profile link", text: $username)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(run)
                if let progress {
                    ProgressView()
                        .controlSize(.small)
                    Text(progress)
                        .foregroundStyle(.secondary)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Look Up", systemImage: "magnifyingglass", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(cleanedName == nil)
                }
            }
            Text("Reads the public profile page and the Arctic Shift archive. The account isn’t notified, and the archive still answers for suspended, deleted, and hidden accounts.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var cleanedName: String? {
        RedditProfileReader.username(from: username)
    }

    @ViewBuilder
    private func results(_ lookup: AccountLookup) -> some View {
        header(lookup)

        MetricGrid {
            if let live = lookup.live {
                if let created = live.created {
                    MetricTile(
                        title: "Account Age",
                        value: created.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)),
                        detail: created.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)),
                        systemImage: "birthday.cake"
                    )
                }
                if let total = live.totalKarma {
                    MetricTile(
                        title: "Karma",
                        value: total.formatted(.number.notation(.compactName)),
                        detail: live.postKarma.map { posts in String(localized: "\(posts.formatted()) posts · \(live.commentKarma?.formatted() ?? "?") comments") },
                        systemImage: "arrow.up.circle",
                        tint: .orange
                    )
                }
                if let contributions = live.contributions {
                    MetricTile(title: "Contributions", value: contributions.formatted(), detail: String(localized: "Posts and comments still up"), systemImage: "square.stack", tint: .mint)
                }
                MetricTile(
                    title: "Verified Email",
                    value: live.trophies.contains("Verified Email") ? String(localized: "Yes") : String(localized: "Not shown"),
                    detail: String(localized: "From the trophy case"),
                    systemImage: "envelope",
                    tint: live.trophies.contains("Verified Email") ? .green : .secondary
                )
                MetricTile(title: "Moderates", value: live.moderates.count.formatted(), systemImage: "shield.lefthalf.filled", tint: .blue)
                if let premium = live.trophies.first(where: { $0.hasPrefix("Reddit Premium") }) {
                    MetricTile(title: "Account Type", value: premium, systemImage: "star.circle", tint: .yellow)
                }
            }
            MetricTile(title: "Archived Posts", value: lookup.archivedPosts.formatted(), systemImage: "doc.richtext", tint: .teal)
            MetricTile(title: "Archived Comments", value: lookup.archivedComments.formatted(), systemImage: "text.bubble", tint: .teal)
            if let first = lookup.firstActiveYear, let last = lookup.lastActiveYear {
                MetricTile(title: "Active", value: first == last ? String(first) : "\(String(first))–\(String(last))", detail: String(localized: "Years with archived activity"), systemImage: "calendar", tint: .indigo)
            }
        }

        if !lookup.signals.isEmpty {
            InsightCard(title: "Worth a Closer Look", systemImage: "exclamationmark.triangle") {
                ForEach(lookup.signals) { signal in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(signal.title).bold()
                            Text(signal.detail)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: signal.systemImage)
                            .foregroundStyle(.orange)
                    }
                }
                Text("Each is a reason to look further, not proof on its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        if !lookup.years.isEmpty {
            InsightCard(title: "Archived Activity by Year", systemImage: "chart.bar") {
                Chart(lookup.years) { year in
                    BarMark(x: .value("Year", String(year.year)), y: .value("Items", year.posts))
                        .foregroundStyle(by: .value("Kind", String(localized: "Posts")))
                    BarMark(x: .value("Year", String(year.year)), y: .value("Items", year.comments))
                        .foregroundStyle(by: .value("Kind", String(localized: "Comments")))
                }
                .frame(height: 180)
            }
        }

        if let live = lookup.live, !live.moderates.isEmpty || !live.trophies.isEmpty {
            HStack(alignment: .top, spacing: Theme.cardSpacing) {
                InsightCard(title: "Moderator Of", systemImage: "shield.lefthalf.filled") {
                    if live.moderates.isEmpty {
                        Text("No public moderator roles.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(live.moderates, id: \.self) { Text(verbatim: $0) }
                }
                InsightCard(title: "Trophy Case", systemImage: "trophy") {
                    FlowLayout(spacing: 6) {
                        ForEach(live.trophies, id: \.self) { trophy in
                            Text(trophy)
                                .font(.callout)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.quaternary, in: .capsule)
                        }
                    }
                }
            }
        }

        HStack(alignment: .top, spacing: Theme.cardSpacing) {
            communities(title: "Posts In", buckets: lookup.postCommunities)
            communities(title: "Comments In", buckets: lookup.commentCommunities)
        }

        if !lookup.gaps.isEmpty {
            InsightCard(title: "Not Available This Time", systemImage: "icloud.slash") {
                ForEach(lookup.gaps, id: \.self) { gap in
                    Text(gap)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func header(_ lookup: AccountLookup) -> some View {
        HStack(spacing: 14) {
            AsyncImage(url: lookup.live?.iconURL) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 56, height: 56)
            .clipShape(.circle)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "u/\(lookup.username)")
                    .font(.title2.bold())
                Label(lookup.status.title, systemImage: lookup.status.systemImage)
                    .foregroundStyle(lookup.status == .active ? .green : .red)
                if let bio = lookup.live?.bio, !bio.isEmpty {
                    Text(bio)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            Spacer()
            Menu("Actions", systemImage: "ellipsis.circle") {
                Button("Open in App", systemImage: "person.crop.circle") {
                    session.openProfiles(lookup.username)
                }
                .disabled(lookup.status != .active)
                Button("Sweep Username on Other Sites", systemImage: "person.badge.key") {
                    sweepHandoff = lookup.username
                    session.destination = .tool(.usernameSweep)
                }
                Button("Find Deleted & Edited", systemImage: "eraser.line.dashed") {
                    sweepHandoff = lookup.username
                    session.destination = .tool(.editRecovery)
                }
                Button("Open on Reddit", systemImage: "safari") {
                    if let url = URL(string: "https://www.reddit.com/user/\(lookup.username)/") { openURL(url) }
                }
                Button("Copy Summary", systemImage: "doc.on.doc") {
                    Pasteboard.copy("u/\(lookup.username)\n" + lookup.summary)
                }
            }
            .fixedSize()
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.panelRadius))
    }

    private func communities(title: LocalizedStringKey, buckets: [ArchiveAggregates.Bucket]) -> some View {
        InsightCard(title: title, systemImage: "person.3") {
            if buckets.isEmpty {
                Text("Nothing archived.")
                    .foregroundStyle(.secondary)
            }
            ForEach(buckets, id: \.key) { bucket in
                LabeledContent("r/\(bucket.key)", value: bucket.count.formatted())
            }
        }
    }

    private func run() {
        guard let name = cleanedName else { return }
        lookup = nil
        progress = String(localized: "Starting…")
        task = Task {
            do {
                let found = try await AccountLookup.run(username: name, client: client) { message in
                    progress = message
                }
                try Task.checkCancellation()
                withAnimation(Theme.animation) {
                    lookup = found
                }
                log.add(ResearchEntry(
                    kind: .finding,
                    title: String(localized: "Account lookup: u/\(name)"),
                    body: found.summary,
                    url: URL(string: "https://www.reddit.com/user/\(name)/"),
                    account: name
                ))
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }
}
