import Foundation

/// What changed on a profile between the last time it was opened and now.
nonisolated struct ProfileChangeReport: Sendable {
    struct VisibilityChange: Identifiable, Sendable {
        let post: ProfileSnapshot.Post
        let from: PostVisibility
        let to: PostVisibility
        var id: String { post.id }
    }

    let username: String
    /// When the profile was last checked, or `nil` if this was the first time.
    let previousDate: Date?
    let newPosts: [ProfileSnapshot.Post]
    /// Posts that were up last time and have since been hidden, removed, or deleted.
    let takenDown: [VisibilityChange]
    /// Posts that came back or changed in other ways.
    let otherChanges: [VisibilityChange]
    /// Posts in the last check that aren't in this one at all.
    let vanished: [ProfileSnapshot.Post]
    /// Whether the two checks searched the same sources, so vanished posts mean something.
    let isComparable: Bool
    let newCommunities: [String]
    let history: [ProfileSnapshot.Check]

    var isFirstCheck: Bool {
        previousDate == nil
    }

    var hasChanges: Bool {
        !newPosts.isEmpty || !takenDown.isEmpty || !otherChanges.isEmpty || !vanished.isEmpty
    }

    init(previous: ProfileSnapshot?, current: ProfileSnapshot) {
        username = current.username
        previousDate = previous?.date

        guard let previous else {
            newPosts = []
            takenDown = []
            otherChanges = []
            vanished = []
            isComparable = true
            newCommunities = []
            history = current.checks
            return
        }

        let before = Dictionary(previous.posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Dictionary(current.posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        newPosts = current.posts.filter { before[$0.id] == nil }.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }

        var down: [VisibilityChange] = []
        var other: [VisibilityChange] = []
        for post in current.posts {
            guard let old = before[post.id], old.visibility != post.visibility,
                  let from = PostVisibility(rawValue: old.visibility),
                  let to = PostVisibility(rawValue: post.visibility) else { continue }
            let change = VisibilityChange(post: post, from: from, to: to)
            if from == .visible {
                down.append(change)
            } else {
                other.append(change)
            }
        }
        takenDown = down
        otherChanges = other

        isComparable = previous.scannedArchive == current.scannedArchive && previous.includesComments == current.includesComments
        vanished = isComparable ? previous.posts.filter { now[$0.id] == nil } : []

        let oldCommunities = Set(previous.posts.map(\.subreddit))
        newCommunities = Array(Set(newPosts.map(\.subreddit)).subtracting(oldCommunities).filter { !$0.isEmpty }).sorted()
        history = current.checks
    }
}
