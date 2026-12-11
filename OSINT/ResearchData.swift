import Foundation

/// Reads what the research tools have already gathered, so later tools can build on it without
/// fetching anything again.
nonisolated enum ResearchData {
    private struct CachedComments: Codable {
        let fetched: Date
        let comments: [ArchivedComment]
    }

    static func commentsFileName(for username: String) -> String {
        "comments-\(username.lowercased()).json"
    }

    /// The archived comments Comment Explorer read for `username`, if any.
    static func comments(for username: String) -> [ArchivedComment]? {
        ResearchCache.load(CachedComments.self, from: commentsFileName(for: username))?.comments
    }

    static func saveComments(_ comments: [ArchivedComment], for username: String) {
        ResearchCache.save(CachedComments(fetched: .now, comments: comments), to: commentsFileName(for: username))
    }

    /// Usernames whose comment histories have been read.
    static func usersWithComments() -> [String] {
        let folder = ResearchCache.url("x").deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return files
            .filter { $0.hasPrefix("comments-") && $0.hasSuffix(".json") }
            .map { String($0.dropFirst("comments-".count).dropLast(".json".count)) }
            .sorted()
    }

    static var events: [ResearchEvent] {
        ResearchCache.load([ResearchEvent].self, from: "events.json") ?? []
    }

    static var notes: [ResearchEntry] {
        ResearchCache.load([ResearchEntry].self, from: "research-log.json") ?? []
    }
}
