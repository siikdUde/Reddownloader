import Foundation

/// Investigation-style findings from a profile's public metadata: what was taken down and when,
/// the account's history as a timeline of events, and signs of scheduled or spam-like posting.
nonisolated struct ProfileForensics: Sendable {
    /// A post that's no longer visible on the profile, as the archive kept it.
    struct TakenDownPost: Identifiable, Sendable {
        let linkID: PostLink.ID
        let title: String
        let subreddit: String
        let created: Date?
        let visibility: PostVisibility
        var id: PostLink.ID { linkID }
    }

    /// Taken-down posts made in one month, by what happened to them.
    struct MonthTakedowns: Identifiable, Sendable {
        let month: Date
        let visibility: PostVisibility
        let count: Int
        var id: String { "\(month.timeIntervalSince1970)-\(visibility.rawValue)" }
    }

    /// The same title posted more than once, often across several communities.
    struct RepeatedTitle: Identifiable, Sendable {
        let title: String
        let count: Int
        let subreddits: [String]
        var id: String { title }
    }

    let takenDown: [TakenDownPost]
    let takedownsByMonth: [MonthTakedowns]
    let events: [AccountEvent]
    let repeatedTitles: [RepeatedTitle]
    let automation: AutomationSignals

    /// How many posts in one UTC day count as a burst: well above the user's usual pace.
    private static let minimumBurst = 4
    /// Gaps at least this long are called out as silences on the timeline.
    private static let silenceDays = 30

    init(profile: RedditProfile) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt

        let entries = profile.links.compactMap { link in link.redditPost.map { (link.id, $0) } }

        // MARK: Taken down

        takenDown = entries
            .filter { $0.1.kind == .post && $0.1.visibility != .visible }
            .map { TakenDownPost(linkID: $0.0, title: $0.1.title, subreddit: $0.1.subreddit, created: $0.1.created, visibility: $0.1.visibility) }

        var monthTally: [Date: [PostVisibility: Int]] = [:]
        for post in takenDown {
            guard let created = post.created, let month = utc.dateInterval(of: .month, for: created)?.start else { continue }
            monthTally[month, default: [:]][post.visibility, default: 0] += 1
        }
        takedownsByMonth = monthTally
            .flatMap { month, kinds in kinds.map { MonthTakedowns(month: month, visibility: $0.key, count: $0.value) } }
            .sorted { $0.month < $1.month }

        // MARK: Timeline

        let dated = entries.compactMap { id, post in post.created.map { (date: $0, post: post) } }.sorted { $0.date < $1.date }
        var events: [AccountEvent] = []

        if let first = dated.first {
            events.append(AccountEvent(date: first.date, kind: .firstPost, detail: first.post.subreddit.isEmpty ? nil : "r/\(first.post.subreddit)"))
        }

        var seenCommunities = Set<String>()
        for entry in dated where !entry.post.subreddit.isEmpty && seenCommunities.insert(entry.post.subreddit).inserted {
            // The very first post already marks its community.
            if entry.date != dated.first?.date {
                events.append(AccountEvent(date: entry.date, kind: .joinedCommunity, detail: "r/\(entry.post.subreddit)"))
            }
        }

        var perDay: [Date: Int] = [:]
        for entry in dated {
            perDay[utc.startOfDay(for: entry.date), default: 0] += 1
        }
        let dayCounts = Array(perDay.values)
        let mean = dayCounts.isEmpty ? 0 : Double(dayCounts.reduce(0, +)) / Double(dayCounts.count)
        let variance = dayCounts.isEmpty ? 0 : dayCounts.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(dayCounts.count)
        let burstThreshold = max(Double(Self.minimumBurst), mean + 3 * variance.squareRoot())
        for (day, count) in perDay where Double(count) >= burstThreshold {
            events.append(AccountEvent(date: day, kind: .burst, detail: String(localized: "\(count) posts in one day")))
        }

        for (earlier, later) in zip(dated, dated.dropFirst()) {
            let days = Int(later.date.timeIntervalSince(earlier.date) / 86_400)
            if days >= Self.silenceDays {
                events.append(AccountEvent(date: earlier.date, kind: .silence, detail: String(localized: "\(days) days without posting"), endDate: later.date))
            }
        }

        if let peak = monthTally.max(by: { $0.value.values.reduce(0, +) < $1.value.values.reduce(0, +) }),
           peak.value.values.reduce(0, +) >= 3 {
            events.append(AccountEvent(date: peak.key, kind: .takedownWave, detail: String(localized: "\(peak.value.values.reduce(0, +)) posts from this month are gone")))
        }

        if let last = dated.last, dated.count > 1 {
            events.append(AccountEvent(date: last.date, kind: .lastPost, detail: last.post.subreddit.isEmpty ? nil : "r/\(last.post.subreddit)"))
        }
        self.events = events.sorted { $0.date < $1.date }

        // MARK: Reposts

        var titleGroups: [String: (title: String, count: Int, subreddits: Set<String>)] = [:]
        for (_, post) in entries where post.kind == .post {
            let key = post.title.lowercased().filter { $0.isLetter || $0.isNumber }
            guard key.count >= 8 else { continue }
            var group = titleGroups[key] ?? (post.title, 0, [])
            group.count += 1
            if !post.subreddit.isEmpty {
                group.subreddits.insert(post.subreddit)
            }
            titleGroups[key] = group
        }
        repeatedTitles = titleGroups.values
            .filter { $0.count > 1 }
            .sorted { $0.count > $1.count }
            .prefix(15)
            .map { RepeatedTitle(title: $0.title, count: $0.count, subreddits: $0.subreddits.sorted()) }

        let repostedCount = titleGroups.values.filter { $0.count > 1 }.reduce(0) { $0 + $1.count }
        let postCount = entries.count { $0.1.kind == .post }
        automation = AutomationSignals(
            dates: dated.map(\.date),
            repostShare: postCount == 0 ? 0 : Double(repostedCount) / Double(postCount)
        )
    }
}
