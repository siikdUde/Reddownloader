import Charts
import SwiftUI

/// What changed on the open profile since it was last opened: new posts, posts that have been
/// taken down, posts that vanished, and communities the user has started posting in.
struct ChangeMonitorPanel: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        if let report = session.currentChangeReport {
            if report.isFirstCheck {
                ContentUnavailableView {
                    Label("Baseline Saved", systemImage: "camera.viewfinder")
                } description: {
                    Text("This is the first time u/\(report.username) has been opened. The next time you open them, everything that changed in between shows up here.")
                }
            } else {
                ScrollView {
                    content(report)
                        .padding()
                }
            }
        } else {
            ProgressView("Comparing with the last check…")
        }
    }

    private func content(_ report: ProfileChangeReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            if let previous = report.previousDate {
                Label {
                    Text("Compared with the check on \(previous.formatted(date: .abbreviated, time: .shortened)) (\(previous.formatted(.relative(presentation: .named))))")
                } icon: {
                    Image(systemName: report.hasChanges ? "exclamationmark.arrow.triangle.2.circlepath" : "checkmark.seal.fill")
                        .foregroundStyle(report.hasChanges ? .orange : .green)
                        .symbolEffect(.bounce, value: report.hasChanges)
                }
                .font(.headline)
                .staggeredEntrance(0)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                IntelTile(title: "New Posts", value: report.newPosts.count.formatted(), systemImage: "plus.circle.fill", tint: .green,
                          explanation: "Posts and comments with media that weren’t there at the last check.")
                IntelTile(title: "Taken Down", value: report.takenDown.count.formatted(), systemImage: "eye.slash.fill", tint: .red,
                          explanation: "Posts that were visible on the profile last time and are now hidden, removed by moderators, or deleted by the user.")
                IntelTile(title: "Vanished", value: report.isComparable ? report.vanished.count.formatted() : "–", systemImage: "questionmark.folder.fill", tint: .purple,
                          explanation: "Posts that were found last time but not this time at all. Only counted when both checks searched the same sources.")
                IntelTile(title: "New Communities", value: report.newCommunities.count.formatted(), systemImage: "person.3.fill",
                          explanation: "Subreddits the user posted in for the first time since the last check.")
            }
            .staggeredEntrance(1)

            if report.history.count > 1 {
                InsightCard(title: "Check History", systemImage: "chart.bar.doc.horizontal") {
                    Chart(report.history, id: \.date) { check in
                        BarMark(x: .value("Check", check.date, unit: .day), y: .value("New", check.new))
                            .foregroundStyle(by: .value("Change", String(localized: "New posts")))
                        BarMark(x: .value("Check", check.date, unit: .day), y: .value("Taken down", check.takenDown))
                            .foregroundStyle(by: .value("Change", String(localized: "Taken down")))
                    }
                    .chartForegroundStyleScale([String(localized: "New posts"): Color.green, String(localized: "Taken down"): Color.red])
                    .frame(height: 160)
                }
                .staggeredEntrance(2)
            }

            if !report.newCommunities.isEmpty {
                InsightCard(title: "New Communities", systemImage: "sparkles") {
                    FlowLayout(spacing: 6) {
                        ForEach(report.newCommunities, id: \.self) { name in
                            Text("r/\(name)")
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Theme.redditTint.opacity(0.15), in: .capsule)
                        }
                    }
                }
                .staggeredEntrance(3)
            }

            if !report.takenDown.isEmpty || !report.otherChanges.isEmpty {
                InsightCard(title: "Status Changes", systemImage: "arrow.left.arrow.right") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(report.takenDown + report.otherChanges) { change in
                            ChangeRow(post: change.post, detail: "\(String(localized: change.from.title)) → \(String(localized: change.to.title))", tint: VisibilityPalette.color(for: change.to))
                        }
                    }
                }
                .staggeredEntrance(4)
            }

            if !report.newPosts.isEmpty {
                InsightCard(title: "New Posts", systemImage: "plus.circle") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(report.newPosts.prefix(100), id: \.id) { post in
                            ChangeRow(post: post, detail: post.isComment ? String(localized: "Comment") : String(localized: "Post"), tint: .green)
                        }
                    }
                }
                .staggeredEntrance(5)
            }

            if !report.vanished.isEmpty {
                InsightCard(title: "Vanished", systemImage: "questionmark.folder") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(report.vanished.prefix(100), id: \.id) { post in
                            ChangeRow(post: post, detail: String(localized: "No longer found"), tint: .purple)
                        }
                    }
                }
                .staggeredEntrance(6)
            }

            if !report.isComparable {
                Label("Last time the archive was searched differently, so posts that vanished can’t be counted reliably.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
