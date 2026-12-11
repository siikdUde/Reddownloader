import SwiftUI

/// A self-contained image of a profile's insights, rendered with `ImageRenderer` for sharing.
/// It uses solid fills instead of glass, which doesn't render outside a window.
struct InsightsShareCard: View {
    let stats: ProfileStats

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("u/\(stats.username)", systemImage: "person.crop.circle.fill")
                    .font(.title)
                    .bold()
                    .foregroundStyle(Theme.redditTint)
                Spacer()
                Text("\(stats.totalPosts) media posts")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }

            Text("Activity")
                .font(.headline)
            ActivityChart(stats: stats, animatesIn: false)

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading) {
                    Text("What’s Still Up")
                        .font(.headline)
                    VisibilityChart(stats: stats)
                }
                VStack(alignment: .leading) {
                    Text("Top Subreddits")
                        .font(.headline)
                    SubredditChart(stats: stats, limit: 5, animatesIn: false)
                }
            }

            Text("Made with Reddownloader")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(width: Theme.shareCardWidth)
        .background(.background)
    }
}
