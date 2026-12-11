import Foundation

/// A Reddit user the person keeps up with. Checking them again downloads only new posts,
/// because files already in the folder are skipped.
nonisolated struct FollowedUser: Identifiable, Hashable, Codable, Sendable {
    let username: String
    var followedAt = Date.now
    /// When the user's posts were last downloaded.
    var lastCheckedAt: Date?
    /// How many new files the last check saved.
    var lastNewFiles: Int?

    var id: String { username.lowercased() }
}
