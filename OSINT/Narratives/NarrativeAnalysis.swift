import Foundation

/// One piece of text an account wrote, with when and where.
nonisolated struct CorpusEntry: Sendable {
    let username: String
    let text: String
    let date: Date
    let subreddit: String
    let isComment: Bool
}

/// How chosen terms spread over time and between accounts, and which phrases are new.
nonisolated struct NarrativeAnalysis: Sendable {
    struct TermSeries: Identifiable, Sendable {
        let term: String
        let total: Int
        let months: [(month: Date, count: Int)]
        /// Accounts using the term, most first.
        let accounts: [(name: String, count: Int)]
        let firstUse: (user: String, date: Date)?
        let communities: [(name: String, count: Int)]
        var id: String { term }
    }

    struct Emerging: Identifiable, Sendable {
        let phrase: String
        let recent: Int
        let before: Int
        let accounts: Int
        var id: String { phrase }
        /// How many times more common the phrase is lately, smoothed so rare phrases don't dominate.
        var lift: Double { (Double(recent) + 1) / (Double(before) + 1) }
    }

    let entryCount: Int
    let accountCount: Int
    let series: [TermSeries]
    /// How often two terms appear in the same post or comment.
    let together: [String: [String: Int]]
    let emerging: [Emerging]

    /// Terms match whole words, ignoring case and accents; quotes aren't needed for phrases.
    static func matches(_ term: String, in text: String) -> Bool {
        // Regular expressions ignore the diacritic option, so both sides are folded first.
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let foldedTerm = term.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: foldedTerm) + "\\b"
        return folded.range(of: pattern, options: .regularExpression) != nil
    }

    static func run(_ corpus: [CorpusEntry], terms: [String], recentDays: Double = 30, calendar: Calendar = .current) -> NarrativeAnalysis {
        let terms = terms.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var hits: [String: [CorpusEntry]] = [:]
        var together: [String: [String: Int]] = [:]
        for entry in corpus {
            let found = terms.filter { matches($0, in: entry.text) }
            for term in found {
                hits[term, default: []].append(entry)
                for other in found where other != term {
                    together[term, default: [:]][other, default: 0] += 1
                }
            }
        }

        func tally(_ names: [String]) -> [(name: String, count: Int)] {
            Dictionary(grouping: names, by: { $0 }).map { (name: $0.key, count: $0.value.count) }.sorted { ($0.count, $1.name) > ($1.count, $0.name) }
        }

        let series = terms.map { term -> TermSeries in
            let entries = hits[term] ?? []
            var monthly: [Date: Int] = [:]
            for entry in entries {
                if let month = calendar.dateInterval(of: .month, for: entry.date)?.start {
                    monthly[month, default: 0] += 1
                }
            }
            let first = entries.min { $0.date < $1.date }
            return TermSeries(
                term: term,
                total: entries.count,
                months: monthly.sorted { $0.key < $1.key }.map { (month: $0.key, count: $0.value) },
                accounts: tally(entries.map(\.username)),
                firstUse: first.map { (user: $0.username, date: $0.date) },
                communities: tally(entries.map(\.subreddit))
            )
        }

        return NarrativeAnalysis(
            entryCount: corpus.count,
            accountCount: Set(corpus.map(\.username)).count,
            series: series,
            together: together,
            emerging: emergingPhrases(corpus, recentDays: recentDays)
        )
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "this", "that", "you", "your", "are", "was", "but", "not", "have", "has", "just", "what",
        "from", "they", "she", "her", "him", "his", "its", "it's", "i'm", "out", "all", "any", "can", "get", "got", "one", "our",
        "too", "how", "who", "why", "when", "into", "about", "some", "more", "would", "will", "there", "their", "them", "than",
        "then", "like", "been", "only", "over", "don't", "dont", "very", "also", "even", "much", "here", "what's", "that's"
    ]

    /// Two-word phrases used by at least two accounts that are much more common in the last
    /// `recentDays` than before.
    static func emergingPhrases(_ corpus: [CorpusEntry], recentDays: Double) -> [Emerging] {
        guard let newest = corpus.map(\.date).max() else { return [] }
        let cutoff = newest.addingTimeInterval(-recentDays * 86_400)
        var recent: [String: Int] = [:]
        var before: [String: Int] = [:]
        var users: [String: Set<String>] = [:]
        for entry in corpus {
            let words = entry.text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
            var seen = Set<String>()
            for (a, b) in zip(words, words.dropFirst()) where a.count > 2 && b.count > 2 && !stopWords.contains(a) && !stopWords.contains(b) {
                let phrase = "\(a) \(b)"
                guard seen.insert(phrase).inserted else { continue }
                if entry.date >= cutoff { recent[phrase, default: 0] += 1 } else { before[phrase, default: 0] += 1 }
                users[phrase, default: []].insert(entry.username)
            }
        }
        return recent
            .filter { $0.value >= 3 && (users[$0.key]?.count ?? 0) >= 2 }
            .map { Emerging(phrase: $0.key, recent: $0.value, before: before[$0.key] ?? 0, accounts: users[$0.key]?.count ?? 0) }
            .filter { $0.lift >= 3 }
            .sorted { ($0.lift, Double($0.recent)) > ($1.lift, Double($1.recent)) }
            .prefix(25)
            .map(\.self)
    }

    /// Titles from every saved account, plus their archived comments where they've been read.
    @concurrent
    static func corpus(includesComments: Bool) async -> [CorpusEntry] {
        let snapshots = await SnapshotStore.all()
        var entries: [CorpusEntry] = []
        struct Cached: Codable { let comments: [ArchivedComment] }
        for snapshot in snapshots {
            for post in snapshot.posts where !post.isComment && !post.title.isEmpty {
                if let date = post.created {
                    entries.append(CorpusEntry(username: snapshot.username, text: post.title, date: date, subreddit: post.subreddit, isComment: false))
                }
            }
            if includesComments, let cached = ResearchCache.load(Cached.self, from: "comments-\(snapshot.username.lowercased()).json") {
                for comment in cached.comments where !comment.isRemovedText {
                    entries.append(CorpusEntry(username: snapshot.username, text: comment.body, date: comment.created, subreddit: comment.subreddit, isComment: true))
                }
            }
        }
        return entries
    }
}
