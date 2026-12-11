import Foundation

/// A real-world date to test an account's activity against, such as an election or a news story.
nonisolated struct ResearchEvent: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var date: Date
    var label: String
}

/// Whether an account's activity changed around each event, compared with its usual level.
nonisolated struct EventCorrelation: Sendable {
    struct Result: Identifiable, Sendable {
        let event: ResearchEvent
        /// Average posts a day in the window before and after the event.
        let before: Double
        let after: Double
        /// How unusual the after-window is, in standard deviations from the account's normal daily level.
        let zScore: Double
        /// Communities used after the event that weren't used in the window before it.
        let newCommunities: [String]
        var id: UUID { event.id }

        var isNotable: Bool { abs(zScore) >= 2 }
    }

    struct Day: Identifiable, Sendable {
        let date: Date
        let count: Int
        var id: Date { date }
    }

    let days: [Day]
    let baseline: Double
    let deviation: Double
    let results: [Result]

    static func run(activity: [(date: Date, subreddit: String)], events: [ResearchEvent], windowDays: Int, calendar: Calendar = .current) -> EventCorrelation {
        guard let first = activity.map(\.date).min(), let last = activity.map(\.date).max() else {
            return EventCorrelation(days: [], baseline: 0, deviation: 0, results: [])
        }
        var counts: [Date: Int] = [:]
        for item in activity {
            counts[calendar.startOfDay(for: item.date), default: 0] += 1
        }
        // Every day in the active span, including silent ones, so averages aren't inflated.
        var days: [Day] = []
        var cursor = calendar.startOfDay(for: first)
        let end = calendar.startOfDay(for: last)
        while cursor <= end {
            days.append(Day(date: cursor, count: counts[cursor] ?? 0))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        let values = days.map { Double($0.count) }
        let mean = values.reduce(0, +) / Double(max(values.count, 1))
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(values.count, 1))
        // The daily spread is scaled to the window's length: an average over n days varies less.
        let deviation = variance.squareRoot()
        let windowDeviation = deviation / Double(max(windowDays, 1)).squareRoot()

        let results = events.sorted { $0.date < $1.date }.map { event -> Result in
            let start = calendar.startOfDay(for: event.date)
            let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: start) ?? start
            let windowEnd = calendar.date(byAdding: .day, value: windowDays, to: start) ?? start
            let beforeItems = activity.filter { $0.date >= windowStart && $0.date < start }
            let afterItems = activity.filter { $0.date >= start && $0.date < windowEnd }
            let before = Double(beforeItems.count) / Double(windowDays)
            let after = Double(afterItems.count) / Double(windowDays)
            let z = windowDeviation > 0 ? (after - mean) / windowDeviation : 0
            let earlier = Set(beforeItems.map { $0.subreddit.lowercased() })
            let newCommunities = Set(afterItems.map(\.subreddit)).filter { !earlier.contains($0.lowercased()) && !$0.isEmpty }.sorted()
            return Result(event: event, before: before, after: after, zScore: z, newCommunities: newCommunities)
        }
        return EventCorrelation(days: days, baseline: mean, deviation: deviation, results: results)
    }

    /// Reads events from CSV lines like `2024-11-05,US election`.
    static func parse(_ text: String) -> [ResearchEvent] {
        let format = Date.ISO8601FormatStyle().year().month().day()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\""))) }
            guard parts.count == 2, let date = try? format.parse(parts[0]) else { return nil }
            return ResearchEvent(date: date, label: parts[1])
        }
    }
}
