import Foundation

/// How the Organizer arranges a job's files into folders.
nonisolated enum OrganizeGrouping: String, CaseIterable, Identifiable, Sendable {
    case community, year, month, status, kind

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .community: "Community"
        case .year: "Year"
        case .month: "Month"
        case .status: "Status"
        case .kind: "Post or Comment"
        }
    }

    var folderName: String {
        switch self {
        case .community: "Organized by Community"
        case .year: "Organized by Year"
        case .month: "Organized by Month"
        case .status: "Organized by Status"
        case .kind: "Organized by Kind"
        }
    }

    /// The folder a post's files go into.
    func group(for item: ExportItem) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        switch self {
        case .community:
            return item.subreddit.isEmpty ? "Unknown" : item.subreddit
        case .year:
            return item.created.map { String(calendar.component(.year, from: $0)) } ?? "Undated"
        case .month:
            guard let created = item.created else { return "Undated" }
            let parts = calendar.dateComponents([.year, .month], from: created)
            return "\(parts.year ?? 0)-\(FolderNaming.zeroPadded(parts.month ?? 0, width: 2))"
        case .status:
            return item.visibility.isEmpty ? "Unknown" : item.visibility.capitalized
        case .kind:
            return item.isComment ? "Comments" : "Posts"
        }
    }
}
