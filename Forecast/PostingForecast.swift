import Foundation

/// Predicts when a user is likely to post next, from when they've posted before.
///
/// Each hour of the week gets a share of the user's activity, with recent posts counting for more
/// (a 60-day half-life). Combined with their recent posting rate, that gives an expected number
/// of posts for every upcoming hour, treated as a Poisson process: the chance of at least one post
/// in an hour with expectation λ is 1 − e^−λ.
nonisolated struct PostingForecast: Sendable {
    struct Slot: Identifiable, Sendable {
        let start: Date
        /// Expected posts in this hour.
        let rate: Double
        var probability: Double { 1 - exp(-rate) }
        var id: Date { start }
    }

    struct Window: Identifiable, Sendable {
        let start: Date
        let end: Date
        /// Chance of at least one post during the whole window.
        let probability: Double
        var id: Date { start }
    }

    struct GapBucket: Identifiable, Sendable {
        let label: String
        let count: Int
        var id: String { label }
    }

    let sampleSize: Int
    let lastPost: Date?
    let postsPerWeek: Double
    /// The next 168 hours, starting with the next whole hour.
    let slots: [Slot]
    /// The likeliest stretches of the coming week, in time order.
    let windows: [Window]
    let chanceNext24Hours: Double
    let expectedNextWeek: Double
    let medianGapHours: Double?
    /// How unusual the current silence is: the share of past gaps shorter than it.
    let silencePercentile: Double?
    let gapBuckets: [GapBucket]
    /// Share of weighted activity by weekday (0 = Sunday) and hour, in the given time zone.
    let weekHourShare: [[Double]]
    let confidence: IntelConfidence

    static let halfLifeDays = 60.0

    static func make(dates unsorted: [Date], now: Date = .now, calendar: Calendar = .current) -> PostingForecast {
        let dates = unsorted.filter { $0 <= now }.sorted()
        let confidence: IntelConfidence = dates.count >= 80 ? .high : dates.count >= 20 ? .medium : .low

        // Recency-weighted hour-of-week histogram.
        var bins = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
        var totalWeight = 0.0
        for date in dates {
            let ageDays = now.timeIntervalSince(date) / 86_400
            let weight = pow(0.5, ageDays / halfLifeDays)
            let parts = calendar.dateComponents([.weekday, .hour], from: date)
            bins[(parts.weekday ?? 1) - 1][parts.hour ?? 0] += weight
            totalWeight += weight
        }
        // A little smoothing keeps never-seen hours possible rather than impossible.
        let smoothing = max(totalWeight, 1) * 0.05 / 168
        let smoothedTotal = totalWeight + smoothing * 168
        let share = bins.map { row in row.map { ($0 + smoothing) / smoothedTotal } }

        // Posting rate: the last 90 days when there's enough, otherwise the long-run rate, fading
        // the longer the account has been quiet.
        let lastPost = dates.last
        // A young account's window is its whole history, so its pace isn't diluted.
        let windowDays = min(90, max(now.timeIntervalSince(dates.first ?? now) / 86_400, 7))
        let recentCount = dates.count { now.timeIntervalSince($0) <= windowDays * 86_400 }
        let recentRate = Double(recentCount) / (windowDays / 7)
        var longRate = 0.0
        if let first = dates.first, let lastPost {
            let spanWeeks = max(lastPost.timeIntervalSince(first) / (7 * 86_400), 1)
            let quietDays = now.timeIntervalSince(lastPost) / 86_400
            longRate = Double(dates.count) / spanWeeks * exp(-quietDays / 60)
        }
        let postsPerWeek = recentCount >= 3 ? recentRate : max(recentRate, longRate)

        let startOfNextHour = calendar.dateInterval(of: .hour, for: now).map(\.end) ?? now
        let slots = (0..<168).compactMap { offset -> Slot? in
            guard let start = calendar.date(byAdding: .hour, value: offset, to: startOfNextHour) else { return nil }
            let parts = calendar.dateComponents([.weekday, .hour], from: start)
            return Slot(start: start, rate: postsPerWeek * share[(parts.weekday ?? 1) - 1][parts.hour ?? 0])
        }

        let next24 = slots.prefix(24).reduce(0) { $0 + $1.rate }
        let week = slots.reduce(0) { $0 + $1.rate }

        // Gaps between consecutive posts.
        var gaps: [Double] = []
        for (earlier, later) in zip(dates, dates.dropFirst()) {
            gaps.append(later.timeIntervalSince(earlier) / 3600)
        }
        let sortedGaps = gaps.sorted()
        let median = sortedGaps.isEmpty ? nil : sortedGaps[sortedGaps.count / 2]
        var silencePercentile: Double?
        if let lastPost, !sortedGaps.isEmpty {
            let silence = now.timeIntervalSince(lastPost) / 3600
            silencePercentile = Double(sortedGaps.count { $0 < silence }) / Double(sortedGaps.count)
        }

        return PostingForecast(
            sampleSize: dates.count,
            lastPost: lastPost,
            postsPerWeek: postsPerWeek,
            slots: slots,
            windows: windows(from: slots),
            chanceNext24Hours: 1 - exp(-next24),
            expectedNextWeek: week,
            medianGapHours: median,
            silencePercentile: silencePercentile,
            gapBuckets: buckets(gaps),
            weekHourShare: share,
            confidence: confidence
        )
    }

    /// Runs of the busiest hours, merged and ranked; the top five come back in time order.
    private static func windows(from slots: [Slot]) -> [Window] {
        guard !slots.isEmpty else { return [] }
        // Busy hours are in the top fifth and above average; ties at the smoothing floor don't count.
        let threshold = slots.map(\.rate).sorted()[Int(Double(slots.count) * 0.8)]
        let mean = slots.reduce(0) { $0 + $1.rate } / Double(slots.count)
        var windows: [Window] = []
        var run: [Slot] = []

        func close() {
            guard let first = run.first, let last = run.last else { return }
            let rate = run.reduce(0) { $0 + $1.rate }
            windows.append(Window(start: first.start, end: last.start.addingTimeInterval(3600), probability: 1 - exp(-rate)))
            run = []
        }

        for slot in slots {
            if slot.rate >= threshold, slot.rate > mean {
                run.append(slot)
            } else {
                close()
            }
        }
        close()
        return Array(windows.sorted { $0.probability > $1.probability }.prefix(5)).sorted { $0.start < $1.start }
    }

    private static func buckets(_ gaps: [Double]) -> [GapBucket] {
        let edges: [(String, Double)] = [
            ("< 1 h", 1), ("1–6 h", 6), ("6–24 h", 24), ("1–3 d", 72), ("3–7 d", 168), ("1–4 wk", 672), ("> 4 wk", .infinity)
        ]
        var counts = Array(repeating: 0, count: edges.count)
        for gap in gaps {
            if let index = edges.firstIndex(where: { gap < $0.1 }) {
                counts[index] += 1
            }
        }
        return zip(edges, counts).map { GapBucket(label: $0.0, count: $1) }
    }

    /// An iCalendar file with the predicted windows, to set reminders around them.
    func calendarFile(for username: String) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        /// iCalendar's UTC form, e.g. `20261210T230000Z`.
        func format(_ date: Date) -> String {
            let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            return String(format: "%04d%02d%02dT%02d%02d%02dZ", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        }
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Reddownloader//Posting Forecast//EN"]
        for window in windows {
            lines += [
                "BEGIN:VEVENT",
                "UID:\(UUID().uuidString)@reddownloader",
                "DTSTAMP:\(format(.now))",
                "DTSTART:\(format(window.start))",
                "DTEND:\(format(window.end))",
                "SUMMARY:u/\(username) likely active (\(Int((window.probability * 100).rounded()))%)",
                "END:VEVENT"
            ]
        }
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
