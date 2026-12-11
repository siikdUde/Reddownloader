import Foundation

/// One year of the activity calendar, worked out once per year rather than on every redraw:
/// its weeks of days, how many posts it holds, and the busiest day for shading.
nonisolated struct CalendarYearLayout: Sendable {
    let year: Int
    /// Years with at least one post, newest first.
    let years: [Int]
    /// Each week as seven optional days, Sunday first; days outside the year are `nil`.
    let weeks: [[Date?]]
    let total: Int
    let maxCount: Int

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// Lays out `year`, or the newest year with posts when `year` is `nil`.
    init(dailyCounts: [Date: Int], year requested: Int? = nil) {
        let calendar = Self.utc
        let years = Set(dailyCounts.keys.map { calendar.component(.year, from: $0) }).sorted(by: >)
        let year = requested ?? years.first ?? calendar.component(.year, from: .now)
        self.years = years
        self.year = year
        maxCount = max(dailyCounts.values.max() ?? 1, 1)
        total = dailyCounts.filter { calendar.component(.year, from: $0.key) == year }.values.reduce(0, +)

        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
            weeks = []
            return
        }
        var days: [Date?] = Array(repeating: nil, count: calendar.component(.weekday, from: start) - 1)
        var day = start
        while day < end {
            days.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end
        }
        while days.count % 7 != 0 {
            days.append(nil)
        }
        weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }
}
