import Foundation

/// Everything one user did in one subreddit.
nonisolated struct CommunityStats: Identifiable, Sendable {
    struct Month: Identifiable, Sendable {
        let start: Date
        let count: Int
        var id: Date { start }
    }

    let name: String
    let links: [PostLink]
    let postCount: Int
    let commentCount: Int
    let videoCount: Int
    let first: Date?
    let last: Date?
    let visibility: [PostVisibility: Int]
    let months: [Month]
    let keywords: [(word: String, count: Int)]

    var id: String { name }
    var total: Int { links.count }

    /// The share of posts here that were removed by moderators or deleted.
    var takedownShare: Double {
        let gone = (visibility[.removed] ?? 0) + (visibility[.deleted] ?? 0)
        return total > 0 ? Double(gone) / Double(total) : 0
    }

    var url: URL? {
        URL(string: "https://www.reddit.com/r/\(name)/")
    }

    enum Sort: String, CaseIterable, Identifiable {
        case mostPosts
        case mostRecent
        case mostRemoved
        case name

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .mostPosts: "Most Posts"
            case .mostRecent: "Most Recent"
            case .mostRemoved: "Most Removed"
            case .name: "Name"
            }
        }
    }

    static func sorted(_ communities: [CommunityStats], by sort: Sort) -> [CommunityStats] {
        switch sort {
        case .mostPosts: communities.sorted { ($0.total, $1.name) > ($1.total, $0.name) }
        case .mostRecent: communities.sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
        case .mostRemoved: communities.sorted { ($0.takedownShare, $0.total) > ($1.takedownShare, $1.total) }
        case .name: communities.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Groups the profile's links by subreddit.
    static func all(from links: [PostLink], calendar: Calendar = .current) -> [CommunityStats] {
        var grouped: [String: [PostLink]] = [:]
        for link in links {
            guard let subreddit = link.redditPost?.subreddit, !subreddit.isEmpty else { continue }
            grouped[subreddit, default: []].append(link)
        }
        return grouped.map { name, links in
            let posts = links.compactMap(\.redditPost)
            let dates = posts.compactMap(\.created).sorted()
            var visibility: [PostVisibility: Int] = [:]
            for post in posts {
                visibility[post.visibility, default: 0] += 1
            }
            var monthly: [Date: Int] = [:]
            for date in dates {
                if let month = calendar.dateInterval(of: .month, for: date)?.start {
                    monthly[month, default: 0] += 1
                }
            }
            return CommunityStats(
                name: name,
                links: links,
                postCount: posts.count { $0.kind == .post },
                commentCount: posts.count { $0.kind == .comment },
                videoCount: posts.count(where: \.isVideo),
                first: dates.first,
                last: dates.last,
                visibility: visibility,
                months: monthly.map { Month(start: $0.key, count: $0.value) }.sorted { $0.start < $1.start },
                keywords: keywords(in: posts.map(\.title))
            )
        }
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "this", "that", "you", "your", "are", "was", "but", "not", "have", "has",
        "just", "what", "from", "they", "she", "her", "him", "his", "its", "it's", "i'm", "out", "all", "any",
        "can", "get", "got", "one", "our", "too", "how", "who", "why", "when", "into", "about", "some", "more",
        "would", "will", "there", "their", "them", "than", "then", "like", "been", "after", "before", "only", "over"
    ]

    static func keywords(in titles: [String], limit: Int = 12) -> [(word: String, count: Int)] {
        var counts: [String: Int] = [:]
        for title in titles {
            let words = title.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            for word in Set(words.map(String.init)) where word.count > 2 && !stopWords.contains(word) {
                counts[word, default: 0] += 1
            }
        }
        return counts
            .filter { $0.value > 1 }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(limit)
            .map { (word: $0.key, count: $0.value) }
    }
}
