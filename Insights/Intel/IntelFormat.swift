import Foundation

/// Shared wording for Behavior Profile numbers, so the cards and the report read the same.
nonisolated enum IntelFormat {
    /// An hour of the day, e.g. "4 AM", for an hour that may be outside 0–23 after shifting.
    static func hour(_ hour: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let normalized = ((hour % 24) + 24) % 24
        let date = calendar.date(from: DateComponents(hour: normalized)) ?? .now
        var style = Date.FormatStyle.dateTime.hour()
        style.timeZone = .gmt
        return date.formatted(style)
    }

    /// A whole-hour UTC offset, e.g. "UTC−4" or "UTC+5".
    static func offset(_ hours: Int) -> String {
        switch hours {
        case 0: "UTC"
        case 1...: "UTC+\(hours)"
        default: "UTC−\(abs(hours))"
        }
    }

    static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }

    /// A span of hours as a friendly duration, e.g. "3 hr" or "2 days".
    static func duration(hours: Double) -> String {
        let style = Duration.UnitsFormatStyle(allowedUnits: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1)
        return Duration.seconds(hours * 3600).formatted(style)
    }

    /// A calendar day in UTC, matching how posts are grouped into days.
    static func day(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        style.timeZone = .gmt
        return date.formatted(style)
    }

    /// A month and year in UTC, e.g. "December 2025".
    static func month(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.timeZone = .gmt
        return date.formatted(style)
    }
}
