import Foundation

/// A post pinned to a case, kept even if the post is later deleted or the profile closed.
nonisolated struct EvidenceItem: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    let username: String
    let postID: String
    let title: String
    let subreddit: String
    let created: Date?
    /// A ``PostVisibility`` raw value at the time it was pinned.
    let visibility: String
    let url: URL
    var note = ""
    var pinnedAt = Date.now
}
