import Foundation

/// One month of an account's history for the Time Machine: its posts, the running total up to
/// it, and which communities were active. Every month from first to last post is included,
/// even quiet ones, so playback keeps an even pace.
nonisolated struct TimeMachineMonth: Identifiable, Sendable {
    let start: Date
    let links: [PostLink]
    let cumulative: Int
    let communities: [(name: String, count: Int)]

    var id: Date { start }

    static func months(in profile: RedditProfile) -> [TimeMachineMonth] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        var byMonth: [Date: [PostLink]] = [:]
        for link in profile.links {
            guard let created = link.redditPost?.created, let month = calendar.dateInterval(of: .month, for: created)?.start else { continue }
            byMonth[month, default: []].append(link)
        }
        guard let first = byMonth.keys.min(), let last = byMonth.keys.max() else { return [] }

        var months: [TimeMachineMonth] = []
        var running = 0
        var month = first
        while month <= last {
            let links = byMonth[month] ?? []
            running += links.count
            var tally: [String: Int] = [:]
            for link in links {
                if let subreddit = link.redditPost?.subreddit, !subreddit.isEmpty {
                    tally[subreddit, default: 0] += 1
                }
            }
            months.append(TimeMachineMonth(
                start: month,
                links: links,
                cumulative: running,
                communities: tally.sorted { $0.value > $1.value }.prefix(10).map { ($0.key, $0.value) }
            ))
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return months
    }
}
