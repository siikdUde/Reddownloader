import Foundation

/// Behavioral patterns worked out from a Reddit profile's public post metadata: when the user is
/// awake, how steadily they post, which communities they joined and when, and what they've deleted.
/// Times are kept in UTC; views shift them into whichever time zone the user chooses in Settings.
nonisolated struct ProfileIntel: Sendable {
    /// The first and last time the user posted in a community.
    struct CommunitySpan: Identifiable, Sendable {
        let name: String
        let first: Date
        let last: Date
        let count: Int
        var id: String { name }
    }

    struct Keyword: Identifiable, Sendable {
        let word: String
        let count: Int
        var id: String { word }
    }

    struct HostShare: Identifiable, Sendable {
        let host: String
        let count: Int
        var id: String { host }
    }

    /// A run of days, e.g. the longest streak of posting every day or the longest silence.
    struct DateRun: Sendable {
        let start: Date
        let end: Date
        let days: Int
    }

    /// The six quietest hours of the day in UTC, taken to be when the user sleeps.
    struct QuietWindow: Sendable {
        let startHourUTC: Int
        let length: Int
        /// The share of posts made during the window; near zero means a clear sleep pattern.
        let share: Double
    }

    let username: String
    let total: Int
    let postCount: Int
    let commentCount: Int

    /// Posts in each hour of the day, UTC, index 0 being midnight.
    let hourlyUTC: [Int]
    let quietWindow: QuietWindow?
    /// The user's likely offset from UTC in hours, assuming they sleep around 4 AM local time.
    let estimatedUTCOffset: Int?
    let timeZoneConfidence: IntelConfidence

    let activeDays: Int
    /// Posts on each day, keyed by the start of the day in UTC.
    let dailyCounts: [Date: Int]
    let longestStreak: DateRun?
    let longestSilence: DateRun?
    let medianGapHours: Double?
    let firstSeen: Date?
    let lastSeen: Date?
    let weekendShare: Double

    let communityCount: Int
    /// The share of posts in the top three communities.
    let topThreeShare: Double
    /// From 0, every post in one community, to 1, posts spread evenly across all of them.
    let diversity: Double
    let communities: [CommunitySpan]

    let deletedShare: Double
    let removedShare: Double
    let hiddenShare: Double
    /// The community where the most of the user's posts were taken down by moderators.
    let mostRemovedIn: (name: String, count: Int)?

    let hosts: [HostShare]
    let videoShare: Double
    let keywords: [Keyword]
    let averageTitleLength: Double

    /// Posts in the last 90 days compared with the 90 before, e.g. 0.5 for 50% more.
    let recentTrend: Double?

    private static let sleepCenterLocalHour = 4
    private static let quietWindowLength = 6

    init(profile: RedditProfile, now: Date = .now, keywordLimit: Int = 30) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt

        username = profile.username
        let posts = profile.links.compactMap(\.redditPost)
        total = posts.count
        postCount = posts.count { $0.kind == .post }
        commentCount = posts.count { $0.kind == .comment }

        // MARK: Rhythm

        var hourly = Array(repeating: 0, count: 24)
        var weekend = 0
        var dates: [Date] = []
        for post in posts {
            guard let created = post.created else { continue }
            dates.append(created)
            hourly[utc.component(.hour, from: created)] += 1
            if utc.isDateInWeekend(created) {
                weekend += 1
            }
        }
        dates.sort()
        hourlyUTC = hourly
        weekendShare = dates.isEmpty ? 0 : Double(weekend) / Double(dates.count)
        firstSeen = dates.first
        lastSeen = dates.last

        let quiet = Self.quietestWindow(in: hourly)
        quietWindow = quiet
        if let quiet, dates.count >= 20 {
            let center = (quiet.startHourUTC + quiet.length / 2) % 24
            var offset = Self.sleepCenterLocalHour - center
            if offset > 12 { offset -= 24 }
            if offset < -11 { offset += 24 }
            estimatedUTCOffset = offset
            timeZoneConfidence = switch (quiet.share, dates.count) {
            case (..<0.06, 100...): .high
            case (..<0.15, 40...): .medium
            default: .low
            }
        } else {
            estimatedUTCOffset = nil
            timeZoneConfidence = .low
        }

        // MARK: Cadence

        var daily: [Date: Int] = [:]
        for date in dates {
            daily[utc.startOfDay(for: date), default: 0] += 1
        }
        dailyCounts = daily
        let days = daily.keys.sorted()
        activeDays = days.count
        longestStreak = Self.longestStreak(in: days, calendar: utc)

        var silence: DateRun?
        var gaps: [Double] = []
        for (earlier, later) in zip(dates, dates.dropFirst()) {
            let gap = later.timeIntervalSince(earlier)
            gaps.append(gap / 3600)
            let gapDays = Int(gap / 86_400)
            if gapDays > (silence?.days ?? 0) {
                silence = DateRun(start: earlier, end: later, days: gapDays)
            }
        }
        longestSilence = silence
        gaps.sort()
        medianGapHours = gaps.isEmpty ? nil : gaps[gaps.count / 2]

        let recent = dates.count { now.timeIntervalSince($0) < 90 * 86_400 }
        let previous = dates.count { (90 * 86_400..<180 * 86_400).contains(now.timeIntervalSince($0)) }
        recentTrend = previous == 0 ? nil : Double(recent - previous) / Double(previous)

        // MARK: Communities

        var spans: [String: (first: Date, last: Date, count: Int)] = [:]
        var tally: [String: Int] = [:]
        var removedTally: [String: Int] = [:]
        for post in posts where !post.subreddit.isEmpty {
            tally[post.subreddit, default: 0] += 1
            if post.visibility == .removed {
                removedTally[post.subreddit, default: 0] += 1
            }
            guard let created = post.created else { continue }
            if let span = spans[post.subreddit] {
                spans[post.subreddit] = (min(span.first, created), max(span.last, created), span.count + 1)
            } else {
                spans[post.subreddit] = (created, created, 1)
            }
        }
        communityCount = tally.count
        let counted = tally.values.reduce(0, +)
        let ranked = tally.values.sorted(by: >)
        topThreeShare = counted == 0 ? 0 : Double(ranked.prefix(3).reduce(0, +)) / Double(counted)
        diversity = Self.evenness(of: ranked)
        communities = spans
            .map { CommunitySpan(name: $0.key, first: $0.value.first, last: $0.value.last, count: $0.value.count) }
            .sorted { $0.count > $1.count }
            .prefix(12)
            .sorted { $0.first < $1.first }
        mostRemovedIn = removedTally.max { $0.value < $1.value }.map { ($0.key, $0.value) }

        // MARK: Footprint

        let postsOnly = posts.filter { $0.kind == .post }
        func share(_ visibility: PostVisibility) -> Double {
            postsOnly.isEmpty ? 0 : Double(postsOnly.count { $0.visibility == visibility }) / Double(postsOnly.count)
        }
        deletedShare = share(.deleted)
        removedShare = share(.removed)
        hiddenShare = share(.hidden)

        var hostTally: [String: Int] = [:]
        for link in profile.links {
            let source = link.redditPost?.archivedMediaURLs.first ?? link.url
            guard var host = source.host()?.lowercased() else { continue }
            if host.hasPrefix("www.") {
                host.removeFirst(4)
            }
            hostTally[host, default: 0] += 1
        }
        hosts = hostTally
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(8)
            .map { HostShare(host: $0.key, count: $0.value) }
        videoShare = posts.isEmpty ? 0 : Double(posts.count(where: \.isVideo)) / Double(posts.count)

        // MARK: Language

        let titles = posts.map(\.title).filter { !$0.isEmpty }
        averageTitleLength = titles.isEmpty ? 0 : Double(titles.reduce(0) { $0 + $1.count }) / Double(titles.count)
        keywords = Self.keywords(in: titles, limit: keywordLimit)
    }

    /// How many of the user's posts are visible on their profile today.
    var survivalShare: Double {
        max(0, 1 - deletedShare - removedShare - hiddenShare)
    }

    /// A short label for how spread out the user's communities are.
    var focusDescription: LocalizedStringResource {
        switch diversity {
        case ..<0.35: "Highly focused"
        case ..<0.65: "A few main communities"
        default: "Wide-ranging"
        }
    }

    // MARK: - Helpers

    private static func quietestWindow(in hourly: [Int]) -> QuietWindow? {
        let total = hourly.reduce(0, +)
        guard total > 0 else { return nil }
        func sum(from start: Int, length: Int) -> Int {
            (0..<length).reduce(0) { $0 + hourly[(start + $1 + 24) % 24] }
        }

        // Ties, common when many hours are silent, go to the window in the middle of the quiet
        // stretch: the one whose two neighboring hours on each side are also quietest.
        var best: (start: Int, sum: Int, score: Int)?
        for start in 0..<24 {
            let windowSum = sum(from: start, length: quietWindowLength)
            let score = windowSum * 10_000 + sum(from: start - 2, length: quietWindowLength + 4)
            if score < best?.score ?? .max {
                best = (start, windowSum, score)
            }
        }
        guard let best else { return nil }
        return QuietWindow(startHourUTC: best.start, length: quietWindowLength, share: Double(best.sum) / Double(total))
    }

    private static func longestStreak(in days: [Date], calendar: Calendar) -> DateRun? {
        guard let first = days.first else { return nil }
        var best = DateRun(start: first, end: first, days: 1)
        var runStart = first
        var length = 1
        for (previous, day) in zip(days, days.dropFirst()) {
            if calendar.dateComponents([.day], from: previous, to: day).day == 1 {
                length += 1
            } else {
                runStart = day
                length = 1
            }
            if length > best.days {
                best = DateRun(start: runStart, end: day, days: length)
            }
        }
        return best
    }

    /// Normalized Shannon entropy of the counts.
    private static func evenness(of counts: [Int]) -> Double {
        let total = Double(counts.reduce(0, +))
        guard counts.count > 1, total > 0 else { return 0 }
        let entropy = counts.reduce(0.0) { result, count in
            let p = Double(count) / total
            return p > 0 ? result - p * log(p) : result
        }
        return entropy / log(Double(counts.count))
    }

    private static let stopWords: Set<String> = [
        "about", "after", "again", "also", "back", "been", "before", "being", "could", "does", "doing",
        "down", "each", "even", "from", "have", "here", "into", "just", "like", "made", "make", "more",
        "most", "much", "only", "other", "over", "really", "same", "should", "some", "still", "such",
        "than", "that", "their", "them", "then", "there", "these", "they", "this", "those", "very",
        "want", "were", "what", "when", "where", "which", "while", "with", "would", "your", "you're",
        "first", "today", "time", "anyone", "know", "think", "thing", "things", "getting", "going"
    ]

    private static func keywords(in titles: [String], limit: Int) -> [Keyword] {
        var tally: [String: Int] = [:]
        for title in titles {
            let words = title.lowercased().split { !$0.isLetter && $0 != "'" }
            for word in Set(words.map(String.init)) where word.count >= 4 && !stopWords.contains(word) {
                tally[word, default: 0] += 1
            }
        }
        return tally
            .filter { $0.value > 1 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(limit)
            .map { Keyword(word: $0.key, count: $0.value) }
    }
}
