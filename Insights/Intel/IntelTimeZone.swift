import Foundation

/// Which clock the Behavior Profile shows times in.
nonisolated enum IntelTimeZone: String, CaseIterable, Identifiable, Sendable {
    /// This device's time zone.
    case mine
    case utc
    /// The user's estimated time zone, worked out from when they seem to sleep.
    case theirs

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .mine: "My time zone"
        case .utc: "UTC"
        case .theirs: "Their estimated time zone"
        }
    }

    /// Hours to add to a UTC hour to show it in this zone.
    func offset(estimated: Int?, now: Date = .now) -> Int {
        switch self {
        case .mine: TimeZone.current.secondsFromGMT(for: now) / 3600
        case .utc: 0
        case .theirs: estimated ?? 0
        }
    }
}
