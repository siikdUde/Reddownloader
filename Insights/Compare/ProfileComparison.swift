import Foundation

/// How alike two Reddit accounts are in where, when, and how they post. Useful to moderators
/// checking whether a new account might be someone returning under another name. Each measure
/// runs from 0 (nothing in common) to 1 (identical).
nonisolated struct ProfileComparison: Sendable {
    let first: ProfileIntel
    let second: ProfileIntel

    /// Communities both have posted in, busiest first.
    let sharedCommunities: [String]
    let communityOverlap: Double
    /// How alike their posting is across the hours of the day.
    let rhythmSimilarity: Double
    /// How alike their posting is across the days of the week.
    let weekdaySimilarity: Double
    /// How many title keywords they share.
    let vocabularyOverlap: Double
    /// Whether their estimated time zones are within an hour of each other.
    let timeZonesMatch: Bool?
    /// The share of the quieter account's active days on which the other also posted.
    let sameDayShare: Double
    /// When one account stopped before the other started, how long the gap was.
    let handoff: Handoff?

    struct Handoff: Sendable {
        let earlier: String
        let later: String
        let lastPost: Date
        let firstPost: Date
        let days: Int
    }

    init(first firstProfile: RedditProfile, second secondProfile: RedditProfile) {
        let first = ProfileIntel(profile: firstProfile, keywordLimit: 60)
        let second = ProfileIntel(profile: secondProfile, keywordLimit: 60)
        self.first = first
        self.second = second

        let firstCommunities = Dictionary(first.communities.map { ($0.name, $0.count) }, uniquingKeysWith: +)
        let secondCommunities = Dictionary(second.communities.map { ($0.name, $0.count) }, uniquingKeysWith: +)
        let allFirst = Set(firstProfile.subreddits)
        let allSecond = Set(secondProfile.subreddits)
        sharedCommunities = allFirst.intersection(allSecond).sorted {
            (firstCommunities[$0, default: 0] + secondCommunities[$0, default: 0]) > (firstCommunities[$1, default: 0] + secondCommunities[$1, default: 0])
        }
        communityOverlap = Self.jaccard(allFirst, allSecond)

        rhythmSimilarity = Self.cosine(first.hourlyUTC.map(Double.init), second.hourlyUTC.map(Double.init))
        weekdaySimilarity = Self.cosine(Self.weekdays(first.dailyCounts), Self.weekdays(second.dailyCounts))
        vocabularyOverlap = Self.jaccard(Set(first.keywords.map(\.word)), Set(second.keywords.map(\.word)))

        if let a = first.estimatedUTCOffset, let b = second.estimatedUTCOffset {
            let difference = abs(a - b)
            timeZonesMatch = min(difference, 24 - difference) <= 1
        } else {
            timeZonesMatch = nil
        }

        let firstDays = Set(first.dailyCounts.keys)
        let secondDays = Set(second.dailyCounts.keys)
        let quieter = min(firstDays.count, secondDays.count)
        sameDayShare = quieter == 0 ? 0 : Double(firstDays.intersection(secondDays).count) / Double(quieter)

        if let firstLast = first.lastSeen, let secondFirst = second.firstSeen, firstLast < secondFirst {
            handoff = Handoff(earlier: first.username, later: second.username, lastPost: firstLast, firstPost: secondFirst,
                              days: Int(secondFirst.timeIntervalSince(firstLast) / 86_400))
        } else if let secondLast = second.lastSeen, let firstFirst = first.firstSeen, secondLast < firstFirst {
            handoff = Handoff(earlier: second.username, later: first.username, lastPost: secondLast, firstPost: firstFirst,
                              days: Int(firstFirst.timeIntervalSince(secondLast) / 86_400))
        } else {
            handoff = nil
        }
    }

    /// An overall likeness score from 0 to 100.
    var score: Int {
        let zone = timeZonesMatch.map { $0 ? 1.0 : 0.0 } ?? 0.5
        let weighted = communityOverlap * 0.3 + rhythmSimilarity * 0.25 + vocabularyOverlap * 0.2 + zone * 0.15 + weekdaySimilarity * 0.1
        return Int((weighted * 100).rounded())
    }

    var verdict: LocalizedStringResource {
        switch score {
        case ..<35: "Little in common"
        case ..<60: "Some overlap"
        case ..<80: "Strong overlap"
        default: "Very similar behavior"
        }
    }

    // MARK: - Helpers

    private static func jaccard<T>(_ a: Set<T>, _ b: Set<T>) -> Double {
        let union = a.union(b).count
        return union == 0 ? 0 : Double(a.intersection(b).count) / Double(union)
    }

    private static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        let dot = zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
        let lengths = a.reduce(0) { $0 + $1 * $1 }.squareRoot() * b.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return lengths == 0 ? 0 : dot / lengths
    }

    /// Posts on each weekday, Sunday first, in UTC.
    private static func weekdays(_ daily: [Date: Int]) -> [Double] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var result = Array(repeating: 0.0, count: 7)
        for (day, count) in daily {
            result[calendar.component(.weekday, from: day) - 1] += Double(count)
        }
        return result
    }
}
