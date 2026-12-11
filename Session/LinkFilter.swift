import Foundation

/// The quick filters above a job's posts.
nonisolated enum LinkFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    /// Posts whose best image scored well in on-device aesthetics analysis.
    case highlights
    /// Reddit posts that are no longer on the profile: hidden, removed, or deleted.
    case gone
    case comments
    case videos
    case saved
    /// Failed, empty, or stopped links.
    case problems

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .all: "All"
        case .highlights: "Highlights"
        case .gone: "Not on Profile"
        case .comments: "Comments"
        case .videos: "Videos"
        case .saved: "Saved"
        case .problems: "Problems"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.grid.2x2"
        case .highlights: "sparkles"
        case .gone: "eye.slash"
        case .comments: "text.bubble"
        case .videos: "play.rectangle"
        case .saved: "checkmark.circle"
        case .problems: "exclamationmark.triangle"
        }
    }

    /// The filters that make sense for the open job; CSVs have no visibility or comments, and
    /// highlights only exist once images have been analyzed.
    static func available(forProfile isProfile: Bool, hasInsights: Bool) -> [LinkFilter] {
        var filters: [LinkFilter] = isProfile ? allCases : [.all, .highlights, .videos, .saved, .problems]
        if !hasInsights {
            filters.removeAll { $0 == .highlights }
        }
        return filters
    }

    func matches(_ link: PostLink, status: LinkStatus, insight: MediaInsight? = nil) -> Bool {
        switch self {
        case .all:
            true
        case .highlights:
            insight?.isHighlight ?? false
        case .gone:
            link.redditPost.map { $0.kind == .post && $0.visibility != .visible } ?? false
        case .comments:
            link.redditPost?.kind == .comment
        case .videos:
            link.redditPost?.isVideo ?? MediaHost.isVideo(link.url)
        case .saved:
            if case .finished = status { true } else { false }
        case .problems:
            switch status {
            case .failed, .noImages, .cancelled: true
            default: false
            }
        }
    }
}
