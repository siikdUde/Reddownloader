import Foundation

/// A compact behavioral fingerprint of a user, built from their saved snapshot, so any two users
/// opened in the past can be compared without loading them again.
nonisolated struct AccountSignature: Identifiable, Sendable {
    let username: String
    let postCount: Int
    let hourly: [Double]
    let weekdays: [Double]
    let days: Set<Date>
    let communities: Set<String>
    let words: Set<String>
    let firstSeen: Date?
    let lastSeen: Date?
    /// Estimated hours from UTC, from the quietest six hours of the day.
    let estimatedOffset: Int?
    /// Posts per month, for the merged timeline.
    let monthly: [Date: Int]

    var id: String { username }

    init(snapshot: ProfileSnapshot) {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        username = snapshot.username.lowercased()
        postCount = snapshot.posts.count

        var hourly = Array(repeating: 0.0, count: 24)
        var weekdays = Array(repeating: 0.0, count: 7)
        var days = Set<Date>()
        var monthly: [Date: Int] = [:]
        var dates: [Date] = []
        for post in snapshot.posts {
            guard let created = post.created else { continue }
            dates.append(created)
            hourly[utc.component(.hour, from: created)] += 1
            weekdays[utc.component(.weekday, from: created) - 1] += 1
            days.insert(utc.startOfDay(for: created))
            if let month = utc.dateInterval(of: .month, for: created)?.start {
                monthly[month, default: 0] += 1
            }
        }
        self.hourly = hourly
        self.weekdays = weekdays
        self.days = days
        self.monthly = monthly
        firstSeen = dates.min()
        lastSeen = dates.max()
        communities = Set(snapshot.posts.map(\.subreddit).filter { !$0.isEmpty })

        var tally: [String: Int] = [:]
        for post in snapshot.posts {
            for word in Set(post.title.lowercased().split { !$0.isLetter }.map(String.init)) where word.count >= 5 {
                tally[word, default: 0] += 1
            }
        }
        words = Set(tally.sorted { $0.value > $1.value }.prefix(60).map(\.key))

        if dates.count >= 20 {
            let windowTotals = (0..<24).map { Self.windowTotal(hourly, from: $0) }
            let quietStart = windowTotals.indices.min { windowTotals[$0] < windowTotals[$1] } ?? 0
            var offset = 4 - (quietStart + 3) % 24
            if offset > 12 { offset -= 24 }
            if offset < -11 { offset += 24 }
            estimatedOffset = offset
        } else {
            estimatedOffset = nil
        }
    }

    /// How alike two users are, from 0 to 1, with the parts that make up the score.
    func likeness(to other: AccountSignature) -> Likeness {
        let communities = Self.jaccard(self.communities, other.communities)
        let rhythm = Self.cosine(hourly, other.hourly)
        let week = Self.cosine(weekdays, other.weekdays)
        let vocabulary = Self.jaccard(words, other.words)
        var zone = 0.5
        if let first = estimatedOffset, let second = other.estimatedOffset {
            let difference = abs(first - second)
            zone = min(difference, 24 - difference) <= 1 ? 1 : 0
        }
        let quieter = min(days.count, other.days.count)
        let sameDays = quieter == 0 ? 0 : Double(days.intersection(other.days).count) / Double(quieter)
        let score = communities * 0.3 + rhythm * 0.25 + vocabulary * 0.2 + zone * 0.15 + week * 0.1
        return Likeness(score: score, communities: communities, rhythm: rhythm, vocabulary: vocabulary, sameDays: sameDays)
    }

    struct Likeness: Sendable {
        let score: Double
        let communities: Double
        let rhythm: Double
        let vocabulary: Double
        let sameDays: Double
    }

    /// Posts in the six hours starting at `start`, wrapping past midnight.
    private static func windowTotal(_ hourly: [Double], from start: Int) -> Double {
        var total = 0.0
        for offset in 0..<6 {
            total += hourly[(start + offset) % 24]
        }
        return total
    }

    private static func jaccard<T>(_ a: Set<T>, _ b: Set<T>) -> Double {
        let union = a.union(b).count
        return union == 0 ? 0 : Double(a.intersection(b).count) / Double(union)
    }

    private static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        let dot = zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
        let length = a.reduce(0) { $0 + $1 * $1 }.squareRoot() * b.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length == 0 ? 0 : dot / length
    }
}
