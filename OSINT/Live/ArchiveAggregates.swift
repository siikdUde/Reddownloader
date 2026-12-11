import Foundation

/// Counts from the Arctic Shift archive without downloading the items themselves: how many
/// posts or comments match per day, week, month, or year, or per author or subreddit. One request
/// summarizes millions of items, which is what makes trend lines and account overviews fast.
nonisolated enum ArchiveAggregates {
    enum Kind: String, Sendable {
        case posts
        case comments
    }

    enum Frequency: String, CaseIterable, Identifiable, Sendable {
        case day, week, month, year
        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .day: "Daily"
            case .week: "Weekly"
            case .month: "Monthly"
            case .year: "Yearly"
            }
        }

        var component: Calendar.Component {
            switch self {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            }
        }
    }

    struct Bucket: Hashable, Sendable {
        let key: String
        let count: Int
    }

    struct DatedCount: Hashable, Sendable {
        let date: Date
        let count: Int
    }

    enum Failure: LocalizedError {
        case busy
        case refused(String)

        var errorDescription: String? {
            switch self {
            case .busy: String(localized: "The Reddit archive is busy. Try again in a minute.")
            case .refused(let reason): String(localized: "The Reddit archive refused the request: \(reason)")
            }
        }
    }

    private static let baseURL = URL(string: "https://arctic-shift.photon-reddit.com/api/")!

    /// Matching items per period from `start` to `end`. `query` must name a subreddit or author,
    /// as the archive requires.
    ///
    /// The archive quietly answers with every count at zero in two cases, so both are avoided:
    /// when the span is long, so it's asked about four years at a time, and when the start isn't
    /// the first moment of a period (midnight, a Monday, the 1st of a month, or New Year's Day), so
    /// each window starts on one.
    static func timeline(_ kind: Kind, frequency: Frequency, query: [URLQueryItem], from start: Date, to end: Date = .now) async throws -> [DatedCount] {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        func periodStart(_ date: Date) -> Date {
            calendar.dateInterval(of: frequency.component, for: date)?.start ?? date
        }
        let day = Date.ISO8601FormatStyle().year().month().day()

        var result: [DatedCount] = []
        var windowStart = periodStart(start)
        while windowStart < end {
            let windowEnd = min(periodStart(calendar.date(byAdding: .year, value: 4, to: windowStart) ?? end), end)
            let bounds = [
                URLQueryItem(name: "after", value: day.format(windowStart)),
                URLQueryItem(name: "before", value: windowEnd == end ? String(Int(end.timeIntervalSince1970)) : day.format(windowEnd))
            ]
            result += try await window(kind, frequency: frequency, query: query + bounds)
            windowStart = windowEnd
            if windowStart < end {
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        return result
    }

    private static func window(_ kind: Kind, frequency: Frequency, query: [URLQueryItem]) async throws -> [DatedCount] {
        let buckets = try await aggregate(kind, by: "created_utc", query: query + [URLQueryItem(name: "frequency", value: frequency.rawValue)])
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return buckets.compactMap { bucket in
            guard let date = (try? format.parse(bucket.key)) ?? (try? Date(bucket.key, strategy: .iso8601)) else { return nil }
            // The archive starts each period at midnight Central European time, which is late the
            // evening before in UTC, so the label moves half a day forward into the right period.
            return DatedCount(date: date.addingTimeInterval(12 * 3_600), count: bucket.count)
        }
    }

    /// The top `limit` values of `field`, e.g. `author` or `subreddit`, among matching items.
    static func top(_ kind: Kind, by field: String, query: [URLQueryItem], limit: Int) async throws -> [Bucket] {
        try await aggregate(kind, by: field, query: query + [URLQueryItem(name: "limit", value: String(limit))])
    }

    private static func aggregate(_ kind: Kind, by field: String, query: [URLQueryItem]) async throws -> [Bucket] {
        var components = URLComponents(url: baseURL.appending(path: "\(kind.rawValue)/search/aggregate"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "aggregate", value: field)] + query
        guard let url = components?.url else { throw Failure.refused("bad query") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 90

        for attempt in 0..<5 {
            try Task.checkCancellation()
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if (200..<300).contains(status), let items = json?["data"] as? [[String: Any]] {
                return items.compactMap { item in
                    let key = item["key"] ?? item[field]
                    guard let key else { return nil }
                    let count = (item["count"] as? Int) ?? Int(item["count"] as? String ?? "") ?? 0
                    return Bucket(key: "\(key)", count: count)
                }
            }
            // The archive answers heavy queries with "Timeout. Maybe slow down a bit"; those are
            // worth retrying, while a mistake in the query isn't.
            let reason = json?["error"] as? String ?? ""
            guard status == 429 || status >= 500 || reason.localizedCaseInsensitiveContains("timeout") || reason.localizedCaseInsensitiveContains("slow down") else {
                throw Failure.refused(reason.isEmpty ? String(status) : reason)
            }
            try await Task.sleep(for: .seconds(2 << attempt))
        }
        throw Failure.busy
    }
}
