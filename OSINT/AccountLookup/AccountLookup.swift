import Foundation

/// Everything that can be learned about one account without opening its profile: Reddit's live
/// record (karma, age, verified email, suspension) next to the archive's record of what it wrote,
/// so a deleted, suspended, or hidden account can still be researched.
struct AccountLookup {
    enum Status {
        case active
        case suspended
        /// Gone from Reddit, with the archive's activity showing its posts are now `[deleted]`.
        case deleted
        /// Gone from Reddit's public record while its posts still carry its name, which is how
        /// a shadowbanned account looks to everyone else.
        case hidden
        /// Gone from Reddit, with nothing archived to tell why.
        case notFound

        var title: LocalizedStringResource {
            switch self {
            case .active: "Active"
            case .suspended: "Suspended"
            case .deleted: "Deleted by Owner"
            case .hidden: "Hidden by Reddit (likely shadowbanned)"
            case .notFound: "Not Found"
            }
        }

        var systemImage: String {
            switch self {
            case .active: "checkmark.circle.fill"
            case .suspended: "hand.raised.fill"
            case .deleted: "trash.fill"
            case .hidden: "eye.slash.fill"
            case .notFound: "questionmark.circle.fill"
            }
        }
    }

    struct YearActivity: Identifiable {
        let year: Int
        let posts: Int
        let comments: Int
        var id: Int { year }
    }

    /// Something unusual worth a closer look. None is proof of anything on its own.
    struct Signal: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let systemImage: String
    }

    let username: String
    let checked = Date.now
    var status = Status.notFound
    /// The live profile card, for an account that still exists.
    var live: RedditLiveClient.Profile?
    var years: [YearActivity] = []
    var postCommunities: [ArchiveAggregates.Bucket] = []
    var commentCommunities: [ArchiveAggregates.Bucket] = []
    /// Archive questions that failed, e.g. because the archive was busy; the rest still shows.
    var gaps: [String] = []

    var archivedPosts: Int { years.reduce(0) { $0 + $1.posts } }
    var archivedComments: Int { years.reduce(0) { $0 + $1.comments } }
    var firstActiveYear: Int? { years.first { $0.posts + $0.comments > 0 }?.year }
    var lastActiveYear: Int? { years.last { $0.posts + $0.comments > 0 }?.year }

    var signals: [Signal] {
        var signals: [Signal] = []
        if let created = live?.created {
            let age = Date.now.timeIntervalSince(created) / 86_400
            if age < 30 {
                signals.append(Signal(title: String(localized: "New account"), detail: String(localized: "Created \(Int(age)) days ago."), systemImage: "sparkles"))
            }
            let createdYear = Calendar.current.component(.year, from: created)
            if let first = firstActiveYear, first - createdYear >= 2 {
                signals.append(Signal(
                    title: String(localized: "Long dormant before first activity"),
                    detail: String(localized: "Created in \(String(createdYear)) but nothing archived until \(String(first)). Aged accounts that suddenly wake up are often bought or reused."),
                    systemImage: "moon.zzz"
                ))
            }
        }
        if let live {
            if let posts = live.postKarma, let comments = live.commentKarma, posts + comments >= 1_000, Double(posts) / Double(posts + comments) > 0.95 {
                signals.append(Signal(
                    title: String(localized: "Karma almost all from posts"),
                    detail: String(localized: "\(posts.formatted()) post karma against \(comments.formatted()) from comments, a common pattern for reposting and karma farming."),
                    systemImage: "arrow.up.square"
                ))
            }
            let archived = archivedPosts + archivedComments
            if let shown = live.contributions, archived >= 50, Double(shown) < Double(archived) * 0.5 {
                let wiped = 1 - Double(shown) / Double(archived)
                signals.append(Signal(
                    title: String(localized: "Much of its history is gone"),
                    detail: String(localized: "Reddit shows \(shown.formatted()) contributions, but the archive saved \(archived.formatted()): about \(wiped.formatted(.percent.precision(.fractionLength(0)))) has been deleted or removed. Deleted & Edited can recover it."),
                    systemImage: "eraser"
                ))
            }
        }
        if let busiest = years.max(by: { $0.posts + $0.comments < $1.posts + $1.comments }), archivedPosts + archivedComments >= 200,
           Double(busiest.posts + busiest.comments) / Double(archivedPosts + archivedComments) > 0.8, years.count(where: { $0.posts + $0.comments > 0 }) > 1 {
            signals.append(Signal(
                title: String(localized: "Activity packed into one year"),
                detail: String(localized: "Over 80% of archived activity is from \(String(busiest.year))."),
                systemImage: "chart.bar.xaxis"
            ))
        }
        return signals
    }

    /// A plain-text record for the research log.
    var summary: String {
        var lines = [String(localized: "Status: \(String(localized: status.title))")]
        if let live {
            if let created = live.created {
                lines.append(String(localized: "Created: \(created.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)))"))
            }
            if let total = live.totalKarma {
                lines.append(String(localized: "Karma: \(total.formatted()) (posts \(live.postKarma?.formatted() ?? "?"), comments \(live.commentKarma?.formatted() ?? "?"))"))
            }
            if let contributions = live.contributions {
                lines.append(String(localized: "Contributions shown on Reddit: \(contributions.formatted())"))
            }
            if !live.moderates.isEmpty {
                lines.append(String(localized: "Moderates: \(live.moderates.joined(separator: ", "))"))
            }
            if !live.trophies.isEmpty {
                lines.append(String(localized: "Trophies: \(live.trophies.joined(separator: ", "))"))
            }
        }
        lines.append(String(localized: "Archived: \(archivedPosts.formatted()) posts, \(archivedComments.formatted()) comments"))
        if let first = firstActiveYear, let last = lastActiveYear {
            lines.append(String(localized: "Archived activity: \(String(first))–\(String(last))"))
        }
        for signal in signals {
            lines.append("• \(signal.title): \(signal.detail)")
        }
        return lines.joined(separator: "\n")
    }
}

extension AccountLookup {
    /// Looks the account up on Reddit and in the archive, reporting each step.
    static func run(username: String, client: RedditLiveClient, progress: (String) -> Void) async throws -> AccountLookup {
        var lookup = AccountLookup(username: username)

        progress(String(localized: "Reading the profile…"))
        let profile = try await client.profile(of: username)
        switch profile.state {
        case .active:
            lookup.live = profile
            lookup.status = .active
        case .suspended:
            lookup.status = .suspended
        case .missing:
            lookup.status = .notFound
        }

        let author = [URLQueryItem(name: "author", value: username)]
        // Reddit opened in June 2005; counting from the start of that year keeps each window on
        // whole years.
        let opening = Date(timeIntervalSince1970: 1_104_537_600)
        let since = [URLQueryItem(name: "after", value: "2005-06-01")]
        progress(String(localized: "Counting archived posts…"))
        let posts = await attempt(String(localized: "Posts per year"), into: &lookup.gaps) {
            try await ArchiveAggregates.timeline(.posts, frequency: .year, query: author, from: opening)
        } ?? []
        progress(String(localized: "Counting archived comments…"))
        let comments = await attempt(String(localized: "Comments per year"), into: &lookup.gaps) {
            try await ArchiveAggregates.timeline(.comments, frequency: .year, query: author, from: opening)
        } ?? []
        var byYear: [Int: (posts: Int, comments: Int)] = [:]
        for item in posts { byYear[Calendar.current.component(.year, from: item.date), default: (0, 0)].posts += item.count }
        for item in comments { byYear[Calendar.current.component(.year, from: item.date), default: (0, 0)].comments += item.count }
        // Only the years from first to last activity, so the chart isn't mostly empty bars.
        let active = byYear.filter { $0.value.posts + $0.value.comments > 0 }.keys
        if let first = active.min(), let last = active.max() {
            lookup.years = (first...last).map { YearActivity(year: $0, posts: byYear[$0]?.posts ?? 0, comments: byYear[$0]?.comments ?? 0) }
        }

        progress(String(localized: "Finding their communities…"))
        lookup.postCommunities = await attempt(String(localized: "Post communities"), into: &lookup.gaps) {
            try await ArchiveAggregates.top(.posts, by: "subreddit", query: author + since, limit: 15)
        } ?? []
        lookup.commentCommunities = await attempt(String(localized: "Comment communities"), into: &lookup.gaps) {
            try await ArchiveAggregates.top(.comments, by: "subreddit", query: author + since, limit: 15)
        } ?? []

        if lookup.status == .notFound, lookup.archivedPosts + lookup.archivedComments > 0 {
            progress(String(localized: "Checking why the account is gone…"))
            lookup.status = try await vanishedStatus(of: username, client: client)
        }
        return lookup
    }

    /// Tells a deleted account from a hidden one. Deleting an account replaces its name with
    /// `[deleted]` on everything it wrote; a shadowbanned account's comments still carry its name.
    private static func vanishedStatus(of username: String, client: RedditLiveClient) async throws -> Status {
        let recent = try await ArchiveClient.comments(byAuthor: username, limit: 5) { _ in }
        for comment in recent where !comment.isRemovedText {
            guard let live = try await client.comment(id: comment.id, postID: comment.postID, subreddit: comment.subreddit) else { continue }
            return live.author.caseInsensitiveCompare(username) == .orderedSame ? .hidden : .deleted
        }
        return .notFound
    }

    /// Runs one archive question, noting a failure instead of ending the whole lookup.
    private static func attempt<Value>(_ name: String, into gaps: inout [String], _ work: () async throws -> Value) async -> Value? {
        do {
            return try await work()
        } catch {
            gaps.append("\(name): \(error.localizedDescription)")
            return nil
        }
    }
}
