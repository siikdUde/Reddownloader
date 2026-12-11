import SwiftUI

/// One step of opening a job, shown as a node in the loading screen's stage tracker.
nonisolated enum LoadingStage: Hashable, Sendable {
    case file
    case profile
    case archivePosts
    case archiveComments

    var title: LocalizedStringResource {
        switch self {
        case .file: "Reading the file"
        case .profile: "Reading the profile"
        case .archivePosts: "Searching deleted posts"
        case .archiveComments: "Searching comments"
        }
    }

    /// A short name for the stage tracker, where space is tight.
    var shortTitle: LocalizedStringResource {
        switch self {
        case .file: "File"
        case .profile: "Profile"
        case .archivePosts: "Archive"
        case .archiveComments: "Comments"
        }
    }

    var systemImage: String {
        switch self {
        case .file: "tablecells"
        case .profile: "person.crop.circle"
        case .archivePosts: "archivebox"
        case .archiveComments: "text.bubble"
        }
    }

    /// What the live count measures during this stage.
    var countLabel: LocalizedStringResource {
        switch self {
        case .file: "rows read"
        case .profile: "posts found"
        case .archivePosts: "posts checked"
        case .archiveComments: "comments checked"
        }
    }

    @MainActor var tint: Color {
        self == .file ? Theme.csvTint : Theme.redditTint
    }
}
