import Charts
import SwiftUI

/// Drills into each subreddit the user posted in: how much, when, what got taken down, recurring
/// words in their titles, and the media they saved there.
struct SubredditExplorerPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var communities: [CommunityStats] = []
    @State private var selection: CommunityStats.ID?
    @State private var sort = CommunityStats.Sort.mostPosts
    @State private var query = ""
    @State private var filesByLink: [PostLink.ID: [URL]] = [:]

    private var shown: [CommunityStats] {
        let sorted = CommunityStats.sorted(communities, by: sort)
        return query.isEmpty ? sorted : sorted.filter { $0.name.localizedStandardContains(query) }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 250)
            Divider()
            if let community = communities.first(where: { $0.id == selection }) {
                detail(community)
                    .id(community.id)
            } else {
                ContentUnavailableView("Choose a Subreddit", systemImage: "list.bullet.rectangle", description: Text("\(communities.count) communities"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            communities = CommunityStats.all(from: session.profile?.links ?? [])
            filesByLink = session.savedFilesByLink()
            selection = CommunityStats.sorted(communities, by: .mostPosts).first?.id
        }
    }

    private var sidebar: some View {
        VStack(spacing: 8) {
            TextField("Filter", text: $query)
                .textFieldStyle(.roundedBorder)
            Picker("Sort", selection: $sort) {
                ForEach(CommunityStats.Sort.allCases) { sort in
                    Text(sort.title).tag(sort)
                }
            }
            List(shown, selection: $selection) { community in
                HStack {
                    Text("r/\(community.name)")
                        .lineLimit(1)
                    Spacer()
                    if community.takedownShare > 0 {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help("\(community.takedownShare.formatted(.percent.precision(.fractionLength(0)))) taken down")
                    }
                    Text(community.total, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .tag(community.id)
            }
            .listStyle(.plain)
        }
        .padding(10)
    }

    private func detail(_ community: CommunityStats) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                HStack {
                    Text("r/\(community.name)")
                        .font(.largeTitle.bold())
                    Spacer()
                    if let url = community.url {
                        Button("Open Subreddit", systemImage: "safari") {
                            openURL(url)
                        }
                    }
                }

                MetricGrid {
                    MetricTile(title: "Posts", value: community.postCount.formatted(), detail: community.commentCount > 0 ? String(localized: "+ \(community.commentCount) comments") : nil, systemImage: "doc.richtext")
                    MetricTile(title: "Active", value: activeSpan(community), detail: community.first.map { String(localized: "Since \($0.formatted(date: .abbreviated, time: .omitted))") }, systemImage: "calendar", tint: .blue)
                    MetricTile(title: "Taken Down", value: community.takedownShare.formatted(.percent.precision(.fractionLength(0))), detail: String(localized: "Removed or deleted"), systemImage: "trash", tint: community.takedownShare > 0.2 ? .red : .orange)
                    MetricTile(title: "Videos", value: community.videoCount.formatted(), systemImage: "film", tint: .purple)
                    MetricTile(title: "Share of User", value: share(of: community), detail: String(localized: "Of everything they posted"), systemImage: "chart.pie", tint: .green)
                }

                if community.months.count > 1 {
                    InsightCard(title: "Activity Over Time", systemImage: "chart.bar") {
                        Chart(community.months) { month in
                            BarMark(x: .value("Month", month.start, unit: .month), y: .value("Posts", month.count))
                                .foregroundStyle(Color.accentColor.gradient)
                        }
                        .frame(height: 160)
                    }
                }

                HStack(alignment: .top, spacing: Theme.cardSpacing) {
                    InsightCard(title: "Status", systemImage: "eye") {
                        ForEach([PostVisibility.visible, .hidden, .removed, .deleted], id: \.self) { visibility in
                            if let count = community.visibility[visibility], count > 0 {
                                LabeledContent(String(localized: visibility.title), value: count.formatted())
                            }
                        }
                    }
                    InsightCard(title: "Recurring Words", systemImage: "textformat") {
                        if community.keywords.isEmpty {
                            Text("No words repeat across titles.")
                                .foregroundStyle(.secondary)
                        } else {
                            FlowLayout(spacing: 6) {
                                ForEach(community.keywords, id: \.word) { keyword in
                                    Text("\(keyword.word) \(keyword.count)")
                                        .font(.callout)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(.tint.opacity(0.15), in: .capsule)
                                }
                            }
                        }
                    }
                }

                mediaCard(community)
                postsCard(community)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func mediaCard(_ community: CommunityStats) -> some View {
        let files = community.links.flatMap { filesByLink[$0.id] ?? [] }
        if !files.isEmpty {
            InsightCard(title: "Saved Media (\(files.count))", systemImage: "photo.on.rectangle") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                    ForEach(files.prefix(60), id: \.self) { file in
                        Button {
                            session.preview(file, among: files)
                        } label: {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { LocalThumbnail(file: file, maxPixelSize: 240) }
                                .clipShape(.rect(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func postsCard(_ community: CommunityStats) -> some View {
        InsightCard(title: "Posts", systemImage: "list.bullet") {
            ForEach(community.links.prefix(100)) { link in
                HStack(alignment: .firstTextBaseline) {
                    Text(link.redditPost?.created?.formatted(date: .numeric, time: .omitted) ?? "—")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 90, alignment: .leading)
                    Text(link.displayTitle)
                        .lineLimit(1)
                    Spacer()
                    if let visibility = link.redditPost?.visibility, visibility != .visible {
                        Text(visibility.title)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .contextMenu {
                    Button("Open Post", systemImage: "safari") {
                        openURL(link.url)
                    }
                }
            }
        }
    }

    private func activeSpan(_ community: CommunityStats) -> String {
        guard let first = community.first, let last = community.last else { return "—" }
        let days = max(Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0, 1)
        return Duration.seconds(Double(days) * 86_400).formatted(.units(allowed: [.days], width: .abbreviated))
    }

    private func share(of community: CommunityStats) -> String {
        let total = max(session.profile?.links.count ?? 1, 1)
        return (Double(community.total) / Double(total)).formatted(.percent.precision(.fractionLength(0)))
    }
}
