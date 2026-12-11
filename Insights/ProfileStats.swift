import Foundation

/// Numbers behind the Insights charts, worked out from a Reddit profile's posts.
nonisolated struct ProfileStats: Sendable {
    /// Posts in one month with one visibility, for the stacked activity chart.
    struct MonthCount: Identifiable, Sendable {
        let month: Date
        let category: String
        let count: Int
        var id: String { "\(month.timeIntervalSince1970)-\(category)" }
    }

    struct NamedCount: Identifiable, Sendable {
        let name: String
        let count: Int
        var id: String { name }
    }

    /// Posts made in one hour of one weekday, for the heatmap. `weekday` counts from 1 (Sunday).
    struct HourCount: Identifiable, Sendable {
        let weekday: Int
        let hour: Int
        let count: Int
        var id: Int { weekday * 100 + hour }
    }

    let username: String
    let totalPosts: Int
    let monthly: [MonthCount]
    let topSubreddits: [NamedCount]
    let visibility: [NamedCount]
    let heatmap: [HourCount]
    let firstPost: Date?
    let lastPost: Date?
    /// The month with the most posts, and how many.
    let busiestMonth: (month: Date, count: Int)?
    /// A sample of post titles, newest first, for the AI summary.
    let sampleTitles: [String]

    init(profile: RedditProfile, calendar: Calendar = .current) {
        username = profile.username
        let posts = profile.links.compactMap(\.redditPost)
        totalPosts = posts.count

        var monthTally: [Date: [String: Int]] = [:]
        var subredditTally: [String: Int] = [:]
        var visibilityTally: [String: Int] = [:]
        var hourTally: [Int: Int] = [:]
        var dates: [Date] = []

        for post in posts {
            let category = post.kind == .comment ? String(localized: "Comment") : String(localized: post.visibility.title)
            visibilityTally[category, default: 0] += 1
            if !post.subreddit.isEmpty {
                subredditTally[post.subreddit, default: 0] += 1
            }
            guard let created = post.created else { continue }
            dates.append(created)

            if let month = calendar.dateInterval(of: .month, for: created)?.start {
                monthTally[month, default: [:]][category, default: 0] += 1
            }
            let parts = calendar.dateComponents([.weekday, .hour], from: created)
            if let weekday = parts.weekday, let hour = parts.hour {
                hourTally[weekday * 100 + hour, default: 0] += 1
            }
        }

        monthly = monthTally
            .flatMap { month, categories in
                categories.map { MonthCount(month: month, category: $0.key, count: $0.value) }
            }
            .sorted { $0.month < $1.month }

        topSubreddits = subredditTally
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(10)
            .map { NamedCount(name: $0.key, count: $0.value) }

        visibility = visibilityTally
            .sorted { $0.value > $1.value }
            .map { NamedCount(name: $0.key, count: $0.value) }

        heatmap = hourTally.map { HourCount(weekday: $0.key / 100, hour: $0.key % 100, count: $0.value) }

        firstPost = dates.min()
        lastPost = dates.max()

        let totals = monthTally.mapValues { $0.values.reduce(0, +) }
        busiestMonth = totals.max { $0.value < $1.value }.map { ($0.key, $0.value) }

        sampleTitles = posts
            .map(\.title)
            .filter { !$0.isEmpty }
            .prefix(60)
            .map { String($0.prefix(120)) }
    }

    /// Average posts per month across the months the user was active.
    var postsPerMonth: Double {
        let months = Set(monthly.map(\.month)).count
        return months == 0 ? 0 : Double(totalPosts) / Double(months)
    }

    /// The weekday and hour with the most posts.
    var peakHour: HourCount? {
        heatmap.max { $0.count < $1.count }
    }
}
