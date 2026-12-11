import Foundation

/// What a user's comment history says about them: where and when they talk, how much, about
/// what, and in which threads.
nonisolated struct CommentStudy: Sendable {
    struct Count: Identifiable, Sendable {
        let name: String
        let count: Int
        var id: String { name }
    }

    struct Month: Identifiable, Sendable {
        let start: Date
        let count: Int
        var id: Date { start }
    }

    let comments: [ArchivedComment]
    let communities: [Count]
    let months: [Month]
    /// Comments per hour of the day, in the current time zone.
    let hours: [Int]
    let keywords: [Count]
    /// Posts the user commented on most, by post ID.
    let busiestThreads: [Count]
    let replyShare: Double
    let averageLength: Double
    let removedCount: Int
    let medianScore: Int?
    let first: Date?
    let last: Date?

    init(_ comments: [ArchivedComment], calendar: Calendar = .current) {
        self.comments = comments.sorted { $0.created > $1.created }
        communities = Self.tally(comments.map(\.subreddit).filter { !$0.isEmpty })
        busiestThreads = Self.tally(comments.map(\.postID)).filter { $0.count > 1 }

        var monthly: [Date: Int] = [:]
        var hours = Array(repeating: 0, count: 24)
        for comment in comments {
            if let month = calendar.dateInterval(of: .month, for: comment.created)?.start {
                monthly[month, default: 0] += 1
            }
            hours[calendar.component(.hour, from: comment.created)] += 1
        }
        months = monthly.map { Month(start: $0.key, count: $0.value) }.sorted { $0.start < $1.start }
        self.hours = hours

        let texts = comments.filter { !$0.isRemovedText }
        keywords = CommunityStats.keywords(in: texts.map(\.body), limit: 30).map { Count(name: $0.word, count: $0.count) }
        replyShare = comments.isEmpty ? 0 : Double(comments.count { !$0.isTopLevel }) / Double(comments.count)
        averageLength = texts.isEmpty ? 0 : Double(texts.reduce(0) { $0 + $1.body.count }) / Double(texts.count)
        removedCount = comments.count(where: \.isRemovedText)
        let scores = comments.compactMap(\.score).sorted()
        medianScore = scores.isEmpty ? nil : scores[scores.count / 2]
        first = comments.map(\.created).min()
        last = comments.map(\.created).max()
    }

    private static func tally(_ names: [String]) -> [Count] {
        var counts: [String: Int] = [:]
        for name in names {
            counts[name, default: 0] += 1
        }
        return counts.map { Count(name: $0.key, count: $0.value) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }

    func csv() -> String {
        var lines = ["id,created_utc,subreddit,post_id,parent_id,score,body"]
        let format = Date.ISO8601FormatStyle()
        for comment in comments {
            lines.append([
                comment.id,
                format.format(comment.created),
                comment.subreddit,
                comment.postID,
                comment.parentID,
                comment.score.map(String.init) ?? "",
                comment.body
            ].map(ResearchCache.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
