import SwiftUI

/// The Insights cards for a Reddit profile, two columns wide when there's room.
struct ProfileInsights: View {
    let stats: ProfileStats
    /// The Behavior Profile findings, once worked out.
    var intel: ProfileIntel?
    /// The Investigation findings, once worked out.
    var forensics: ProfileForensics?
    /// Shows a post in the inspector.
    var inspect: (PostLink.ID) -> Void = { _ in }

    var body: some View {
        VStack(spacing: Theme.cardSpacing) {
            KeyNumbersRow(stats: stats)
                .staggeredEntrance(0)

            AISummaryCard(stats: stats)
                .staggeredEntrance(1)

            InsightCard(title: "Activity", systemImage: "chart.bar.xaxis") {
                ActivityChart(stats: stats)
            }
            .staggeredEntrance(2)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Theme.sourceCardWidth), spacing: Theme.cardSpacing, alignment: .top)],
                spacing: Theme.cardSpacing
            ) {
                InsightCard(title: "What’s Still Up", systemImage: "eye") {
                    VisibilityChart(stats: stats)
                }
                InsightCard(title: "When They Post", systemImage: "clock") {
                    PostingHeatmap(stats: stats)
                }
            }
            .staggeredEntrance(3)

            if !stats.topSubreddits.isEmpty {
                InsightCard(title: "Top Subreddits", systemImage: "person.3") {
                    SubredditChart(stats: stats)
                }
                .staggeredEntrance(4)
            }

            if let intel {
                BehaviorProfileSection(intel: intel)
                    .padding(.top, 8)
                    .staggeredEntrance(5)
            }

            if let forensics {
                InvestigationSection(forensics: forensics, inspect: inspect)
                    .padding(.top, 8)
                    .staggeredEntrance(6)
            }
        }
        .padding()
    }
}

#Preview {
    ScrollView {
        ProfileInsights(stats: ProfileStats(profile: .sample), intel: ProfileIntel(profile: .sample))
    }
    .frame(width: 760, height: 1100)
    .environment(DownloadSession())
}
