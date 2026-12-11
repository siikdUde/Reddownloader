#if DEBUG
import Foundation

extension RedditProfile {
    /// A made-up profile with a year and a half of varied posts, for previews.
    static let sample: RedditProfile = {
        let subreddits = ["EarthPorn", "pics", "CityPorn", "itookapicture", "analog", "AccidentalWesAnderson"]
        let removals: [String?] = [nil, nil, nil, nil, nil, nil, "deleted", "moderator"]
        var generator = SystemRandomNumberGenerator()
        let now = Date.now

        let posts = (0..<180).map { index in
            // Evenings and weekends are busier, so the heatmap has a shape.
            let daysAgo = Double(index) * 3 + Double(Int.random(in: 0...2, using: &generator))
            let hour = [9, 13, 18, 19, 20, 21, 22].randomElement(using: &generator) ?? 20
            let created = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now.addingTimeInterval(-daysAgo * 86_400)) ?? now
            return RedditArchive.Post(
                id: String(100_000 + index, radix: 36),
                kind: index.isMultiple(of: 9) ? .comment : .post,
                created: created,
                permalink: URL(string: "https://www.reddit.com/comments/\(index)")!,
                title: ["Golden hour over the ridge", "Rainy street at night", "Found this on a film roll", "Morning fog in the valley"][index % 4],
                subreddit: subreddits[min(index % 11, subreddits.count - 1)],
                mediaURLs: [URL(string: "https://i.redd.it/sample\(index).jpg")!],
                removedBy: removals[index % removals.count]
            )
        }

        return RedditProfile(
            username: "sample_photographer",
            livePosts: [],  // Archive-only, so the sample also shows hidden posts.
            archivedPosts: posts.filter { $0.kind == .post },
            archivedComments: posts.filter { $0.kind == .comment }
        )
    }()
}
#endif
