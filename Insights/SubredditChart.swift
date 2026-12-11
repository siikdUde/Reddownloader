import SwiftUI

/// The subreddits posted to most, as horizontal bars with each name above its bar.
struct SubredditChart: View {
    let stats: ProfileStats
    var limit = 10
    var animatesIn = true

    var body: some View {
        RankedBarChart(
            items: stats.topSubreddits.prefix(limit).map { (name: "r/\($0.name)", count: $0.count) },
            tint: Theme.redditTint,
            animatesIn: animatesIn
        )
    }
}
