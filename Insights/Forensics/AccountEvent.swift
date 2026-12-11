import SwiftUI

/// One moment in an account's history, for the event timeline.
nonisolated struct AccountEvent: Identifiable, Sendable {
    enum Kind: Sendable {
        case firstPost
        case joinedCommunity
        case burst
        case silence
        case takedownWave
        case lastPost
    }

    let date: Date
    let kind: Kind
    var detail: String?
    /// When a silence ended.
    var endDate: Date?

    var id: String { "\(kind)-\(date.timeIntervalSince1970)-\(detail ?? "")" }

    var title: LocalizedStringResource {
        switch kind {
        case .firstPost: "First post seen"
        case .joinedCommunity: "Started posting in a new community"
        case .burst: "Burst of activity"
        case .silence: "Went quiet"
        case .takedownWave: "Most takedowns"
        case .lastPost: "Latest post"
        }
    }

    var systemImage: String {
        switch kind {
        case .firstPost: "flag.fill"
        case .joinedCommunity: "person.3.fill"
        case .burst: "bolt.fill"
        case .silence: "pause.circle.fill"
        case .takedownWave: "trash.fill"
        case .lastPost: "clock.fill"
        }
    }

    @MainActor var tint: Color {
        switch kind {
        case .firstPost: .green
        case .joinedCommunity: Theme.redditTint
        case .burst: .yellow
        case .silence: .gray
        case .takedownWave: .red
        case .lastPost: .blue
        }
    }
}
