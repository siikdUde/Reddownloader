import Foundation

/// How often terms come up in chosen communities over time, measured across the whole archive
/// rather than a sample: raw counts, the share of all activity they make up, where they peak, and
/// which accounts drive them.
nonisolated struct RedditTrends: Sendable {
    struct Point: Identifiable, Hashable, Sendable {
        let term: String
        let date: Date
        let count: Int
        /// Matches per 10,000 items in the same communities and period, when measured.
        let rate: Double?
        var id: String { term + "|" + date.ISO8601Format() }
    }

    struct TermSummary: Identifiable, Hashable, Sendable {
        let term: String
        let total: Int
        let peak: Point?
        /// The latest full period against the average of all those before it.
        let momentum: Double?
        let drivers: [ArchiveAggregates.Bucket]
        var id: String { term }
    }

    enum Source: String, CaseIterable, Identifiable, Sendable {
        case comments, posts, both
        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .comments: "Comments"
            case .posts: "Posts"
            case .both: "Both"
            }
        }

        var kinds: [ArchiveAggregates.Kind] {
            switch self {
            case .comments: [.comments]
            case .posts: [.posts]
            case .both: [.posts, .comments]
            }
        }
    }

    let terms: [String]
    let subreddits: [String]
    let source: Source
    let frequency: ArchiveAggregates.Frequency
    let start: Date
    var points: [Point] = []
    var summaries: [TermSummary] = []
    var gaps: [String] = []

    var isNormalized: Bool { points.contains { $0.rate != nil } }

    /// Measures every term in every community. Each request covers one term, community, and kind,
    /// as the archive only searches text within a named community.
    static func measure(
        terms: [String],
        subreddits: [String],
        source: Source,
        frequency: ArchiveAggregates.Frequency,
        start: Date,
        normalizes: Bool,
        progress: @escaping @Sendable (String) async -> Void
    ) async throws -> RedditTrends {
        var trends = RedditTrends(terms: terms, subreddits: subreddits, source: source, frequency: frequency, start: start)
        let after = URLQueryItem(name: "after", value: String(Int(start.timeIntervalSince1970)))
        let calendar = Calendar(identifier: .gregorian)

        func bucket(_ date: Date) -> Date {
            calendar.dateInterval(of: frequency.component, for: date)?.start ?? date
        }

        // The activity in each period with no term, to turn counts into rates.
        var baseline: [Date: Int] = [:]
        if normalizes {
            for subreddit in subreddits {
                for kind in source.kinds {
                    try Task.checkCancellation()
                    await progress(String(localized: "Measuring all activity in r/\(subreddit)…"))
                    do {
                        let counts = try await ArchiveAggregates.timeline(kind, frequency: frequency, query: [URLQueryItem(name: "subreddit", value: subreddit)], from: start)
                        for item in counts { baseline[bucket(item.date), default: 0] += item.count }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        trends.gaps.append("r/\(subreddit) baseline: \(error.localizedDescription)")
                    }
                    try await Task.sleep(for: .milliseconds(600))
                }
            }
        }

        for term in terms {
            var series: [Date: Int] = [:]
            var drivers: [String: Int] = [:]
            for subreddit in subreddits {
                for kind in source.kinds {
                    try Task.checkCancellation()
                    await progress(String(localized: "“\(term)” in r/\(subreddit)…"))
                    let match = [
                        URLQueryItem(name: "subreddit", value: subreddit),
                        // For posts, the archive's per-period counts only filter by `query`, which
                        // covers both title and text; `title` alone comes back as all zeros.
                        URLQueryItem(name: kind == .posts ? "query" : "body", value: term)
                    ]
                    do {
                        for item in try await ArchiveAggregates.timeline(kind, frequency: frequency, query: match, from: start) {
                            series[bucket(item.date), default: 0] += item.count
                        }
                        try await Task.sleep(for: .milliseconds(600))
                        for driver in try await ArchiveAggregates.top(kind, by: "author", query: match + [after], limit: 15) where driver.key != "[deleted]" && driver.key != "AutoModerator" {
                            drivers[driver.key, default: 0] += driver.count
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        trends.gaps.append("“\(term)” in r/\(subreddit): \(error.localizedDescription)")
                    }
                    try await Task.sleep(for: .milliseconds(600))
                }
            }

            let points = series.keys.sorted().map { date in
                let count = series[date] ?? 0
                let rate = baseline[date].flatMap { $0 > 0 ? Double(count) / Double($0) * 10_000 : nil }
                return Point(term: term, date: date, count: count, rate: rate)
            }
            trends.points += points
            trends.summaries.append(TermSummary(
                term: term,
                total: points.reduce(0) { $0 + $1.count },
                peak: points.max { $0.count < $1.count },
                momentum: momentum(points.map(\.count)),
                drivers: drivers.sorted { $0.value > $1.value }.prefix(10).map { ArchiveAggregates.Bucket(key: $0.key, count: $0.value) }
            ))
        }
        return trends
    }

    /// The last complete period against the average before it; the current period is still
    /// filling up, so it's left out.
    private static func momentum(_ counts: [Int]) -> Double? {
        let complete = counts.dropLast()
        guard complete.count >= 3, let latest = complete.last else { return nil }
        let earlier = complete.dropLast()
        let average = Double(earlier.reduce(0, +)) / Double(earlier.count)
        return average > 0 ? Double(latest) / average : nil
    }

    func csv() -> String {
        let format = Date.ISO8601FormatStyle()
        var lines = ["term,period_start,count,per_10000"]
        for point in points {
            lines.append([point.term, format.format(point.date), String(point.count), point.rate.map { String(format: "%.2f", $0) } ?? ""]
                .map(ResearchCache.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}
