import Foundation

/// The ways a node can grow the board, each drawing on data the app already has or can fetch.
nonisolated enum BoardExpansion: String, CaseIterable, Identifiable, Sendable {
    case communities
    case coordinated
    case similarWriters
    case domains
    case topPosters
    case savedMembers
    case linkingAccounts

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .communities: "Communities they post in"
        case .coordinated: "Accounts acting in sync"
        case .similarWriters: "Accounts that write alike"
        case .domains: "Sites they link to"
        case .topPosters: "Busiest posters (last 30 days)"
        case .savedMembers: "Saved accounts active here"
        case .linkingAccounts: "Saved accounts linking here"
        }
    }

    var systemImage: String {
        switch self {
        case .communities: "person.3"
        case .coordinated: "point.3.connected.trianglepath.dotted"
        case .similarWriters: "signature"
        case .domains: "globe"
        case .topPosters: "chart.bar"
        case .savedMembers: "person.crop.rectangle.stack"
        case .linkingAccounts: "link"
        }
    }

    static func available(for kind: BoardNode.Kind) -> [BoardExpansion] {
        switch kind {
        case .account: [.communities, .coordinated, .similarWriters, .domains]
        case .community: [.topPosters, .savedMembers]
        case .domain: [.linkingAccounts]
        case .note: []
        }
    }
}

/// A new connection found by an expansion.
nonisolated struct BoardFinding: Sendable {
    let kind: BoardNode.Kind
    let value: String
    let label: String
    let weight: Double
}

nonisolated enum BoardExpander {
    static func expand(_ node: BoardNode, with expansion: BoardExpansion) async throws -> [BoardFinding] {
        let name = node.value.lowercased()
        switch expansion {
        case .communities:
            guard let snapshot = SnapshotStore.load(node.value) else { return [] }
            var counts: [String: Int] = [:]
            for post in snapshot.posts where !post.subreddit.isEmpty { counts[post.subreddit, default: 0] += 1 }
            for comment in ResearchData.comments(for: name) ?? [] { counts[comment.subreddit, default: 0] += 1 }
            return counts.sorted { $0.value > $1.value }.prefix(8).map {
                BoardFinding(kind: .community, value: $0.key, label: String(localized: "\($0.value) items"), weight: Double($0.value))
            }

        case .coordinated:
            let snapshots = await SnapshotStore.all()
            var settings = CoordinationAnalysis.Settings()
            settings.comparesImages = false
            let analysis = await CoordinationAnalysis.run(snapshots: snapshots, imageFolders: [:], settings: settings) { _, _ in }
            return analysis.pairs.filter { $0.first == name || $0.second == name }.prefix(8).map { pair in
                let other = pair.first == name ? pair.second : pair.first
                return BoardFinding(kind: .account, value: other, label: String(localized: "in sync: \(String(localized: pair.level.title).lowercased())"), weight: pair.score)
            }

        case .similarWriters:
            let users = ResearchData.usersWithComments()
            guard users.contains(name) else { return [] }
            let profiles = users.compactMap { user in
                ResearchData.comments(for: user).map { StyleProfile(username: user, texts: $0.filter { !$0.isRemovedText }.map(\.body)) }
            }
            return Stylometry.compare(profiles).pairs
                .filter { ($0.first == name || $0.second == name) && $0.score >= 0.55 }
                .prefix(5)
                .map { pair in
                    BoardFinding(kind: .account, value: pair.first == name ? pair.second : pair.first, label: String(localized: "writes alike \(pair.score.formatted(.percent.precision(.fractionLength(0))))"), weight: pair.score * 10)
                }

        case .domains:
            let comments = ResearchData.comments(for: name) ?? []
            return DomainIntel.mentions(links: [], comments: comments, imageTexts: []).prefix(8).map {
                BoardFinding(kind: .domain, value: $0.domain, label: String(localized: "\($0.count) links"), weight: Double($0.count))
            }

        case .topPosters:
            let after = String(Int(Date.now.addingTimeInterval(-30 * 86_400).timeIntervalSince1970))
            let posts = try await ArchiveClient.posts(matching: [URLQueryItem(name: "subreddit", value: node.value), URLQueryItem(name: "after", value: after)], limit: 500) { _ in }
            var counts: [String: Int] = [:]
            for post in posts where post.author != "[deleted]" && post.author != "AutoModerator" { counts[post.author, default: 0] += 1 }
            return counts.sorted { $0.value > $1.value }.prefix(8).map {
                BoardFinding(kind: .account, value: $0.key, label: String(localized: "\($0.value) posts"), weight: Double($0.value))
            }

        case .savedMembers:
            return await SnapshotStore.all().compactMap { snapshot in
                let count = snapshot.posts.count { $0.subreddit.lowercased() == name }
                return count > 0 ? BoardFinding(kind: .account, value: snapshot.username, label: String(localized: "\(count) items"), weight: Double(count)) : nil
            }
            .sorted { $0.weight > $1.weight }
            .prefix(12)
            .map(\.self)

        case .linkingAccounts:
            return ResearchData.usersWithComments().compactMap { user in
                let comments = ResearchData.comments(for: user) ?? []
                let count = DomainIntel.mentions(links: [], comments: comments, imageTexts: []).first { $0.domain == name }?.count ?? 0
                return count > 0 ? BoardFinding(kind: .account, value: user, label: String(localized: "\(count) links"), weight: Double(count)) : nil
            }
        }
    }
}
