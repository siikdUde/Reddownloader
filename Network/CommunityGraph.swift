import Foundation

/// The user's main communities as a network: two communities are linked when the user posted
/// in both during the same week, and the link is stronger the more weeks that happened.
nonisolated struct CommunityGraph: Sendable {
    struct Node: Identifiable, Sendable {
        let id: Int
        let name: String
        let count: Int
        let first: Date?
        let last: Date?
    }

    struct Edge: Identifiable, Sendable {
        let from: Int
        let to: Int
        /// Weeks in which the user posted in both communities.
        let sharedWeeks: Int
        var id: String { "\(from)-\(to)" }
    }

    let nodes: [Node]
    let edges: [Edge]

    var maxCount: Int { max(nodes.map(\.count).max() ?? 1, 1) }
    var maxWeight: Int { max(edges.map(\.sharedWeeks).max() ?? 1, 1) }

    init(profile: RedditProfile, limit: Int = 24) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt

        var counts: [String: Int] = [:]
        var spans: [String: (first: Date, last: Date)] = [:]
        var weeks: [String: Set<Int>] = [:]
        for post in profile.links.compactMap(\.redditPost) where !post.subreddit.isEmpty {
            counts[post.subreddit, default: 0] += 1
            guard let created = post.created else { continue }
            let span = spans[post.subreddit]
            spans[post.subreddit] = (min(span?.first ?? created, created), max(span?.last ?? created, created))
            let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: created)
            weeks[post.subreddit, default: []].insert((parts.yearForWeekOfYear ?? 0) * 100 + (parts.weekOfYear ?? 0))
        }

        let top = counts.sorted { $0.value > $1.value }.prefix(limit).map(\.key)
        nodes = top.enumerated().map { index, name in
            Node(id: index, name: name, count: counts[name] ?? 0, first: spans[name]?.first, last: spans[name]?.last)
        }

        var edges: [Edge] = []
        for first in nodes.indices {
            for second in nodes.indices where second > first {
                let shared = weeks[nodes[first].name, default: []].intersection(weeks[nodes[second].name, default: []]).count
                if shared > 0 {
                    edges.append(Edge(from: first, to: second, sharedWeeks: shared))
                }
            }
        }
        self.edges = edges
    }

    /// The communities linked to `node`, strongest first.
    func neighbors(of node: Int) -> [(node: Node, weeks: Int)] {
        edges.compactMap { edge -> (Node, Int)? in
            if edge.from == node { return (nodes[edge.to], edge.sharedWeeks) }
            if edge.to == node { return (nodes[edge.from], edge.sharedWeeks) }
            return nil
        }
        .sorted { $0.1 > $1.1 }
    }
}
