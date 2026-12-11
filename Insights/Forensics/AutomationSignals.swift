import Foundation

/// Signs that posts are scheduled or mass-produced rather than made by hand, each from 0 (none)
/// to 1 (strong), and an overall score. These are hints only: some people really are that regular.
nonisolated struct AutomationSignals: Sendable {
    /// How evenly spaced posts are. Scheduled posting has nearly identical gaps.
    let regularity: Double
    /// The share of posts made within two minutes of the previous one.
    let rapidFire: Double
    /// How strongly posts cluster on one minute of the hour, e.g. always at :00.
    let minuteClustering: Double
    /// The most common minute of the hour, when there's a clear one.
    let favoriteMinute: Int?
    /// The share of posts whose title was used more than once.
    let repostShare: Double
    /// Too few dated posts to judge.
    let isInconclusive: Bool

    private static let minimumPosts = 15

    init(dates: [Date], repostShare: Double) {
        self.repostShare = repostShare
        isInconclusive = dates.count < Self.minimumPosts

        let gaps = zip(dates, dates.dropFirst()).map { $1.timeIntervalSince($0) }.filter { $0 > 0 }
        if gaps.count >= 2 {
            let mean = gaps.reduce(0, +) / Double(gaps.count)
            let deviation = (gaps.reduce(0) { $0 + pow($1 - mean, 2) } / Double(gaps.count)).squareRoot()
            // People post in bursts, so their gaps vary a lot (a coefficient of variation well over 1).
            let variation = mean > 0 ? deviation / mean : 1
            regularity = min(max(1 - variation, 0), 1)
            rapidFire = Double(gaps.count { $0 < 120 }) / Double(gaps.count)
        } else {
            regularity = 0
            rapidFire = 0
        }

        var minutes = Array(repeating: 0, count: 60)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        for date in dates {
            minutes[utc.component(.minute, from: date)] += 1
        }
        let top = minutes.enumerated().max { $0.element < $1.element }
        if let top, !dates.isEmpty {
            let share = Double(top.element) / Double(dates.count)
            // Evenly spread posts put about 1/60 on each minute.
            minuteClustering = min(max((share - 1.0 / 60) / 0.3, 0), 1)
            favoriteMinute = minuteClustering > 0.3 ? top.offset : nil
        } else {
            minuteClustering = 0
            favoriteMinute = nil
        }
    }

    /// An overall score from 0 to 100.
    var score: Int {
        guard !isInconclusive else { return 0 }
        let weighted = regularity * 0.3 + rapidFire * 0.25 + minuteClustering * 0.25 + min(repostShare * 2, 1) * 0.2
        return Int((weighted * 100).rounded())
    }

    var verdict: LocalizedStringResource {
        if isInconclusive {
            return "Not enough posts to judge"
        }
        switch score {
        case ..<25: return "Looks hand-made"
        case ..<50: return "A few automation signs"
        default: return "Strong automation signs"
        }
    }
}
