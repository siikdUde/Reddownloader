import SwiftUI

/// Archives of Reddit posts and comments. Each kept its own copy, so between them they often
/// hold things the other missed or lost.
nonisolated enum RedditArchiveSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case arcticShift
    case pullPush

    var id: Self { self }

    var title: String {
        switch self {
        case .arcticShift: "Arctic Shift"
        case .pullPush: "PullPush"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .arcticShift: "Captures posts and comments within moments of posting"
        case .pullPush: "The community successor to Pushshift, with its own history"
        }
    }

    var tint: Color {
        switch self {
        case .arcticShift: .indigo
        case .pullPush: .mint
        }
    }
}

/// Which archives to read from: one, or all of them merged.
nonisolated enum ArchiveSelection: String, CaseIterable, Identifiable, Sendable {
    case arcticShift
    case pullPush
    case all

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .arcticShift: "Arctic Shift"
        case .pullPush: "PullPush"
        case .all: "All Archives"
        }
    }

    var sources: [RedditArchiveSource] {
        switch self {
        case .arcticShift: [.arcticShift]
        case .pullPush: [.pullPush]
        case .all: RedditArchiveSource.allCases
        }
    }
}
