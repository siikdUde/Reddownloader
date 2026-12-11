import Foundation
import NaturalLanguage

/// How a user writes, from their post titles, using Apple's on-device Natural Language framework:
/// the mood of titles over time, which languages they're in, emoji, and writing habits.
nonisolated struct TitleLanguageAnalysis: Sendable {
    struct ScoredTitle: Identifiable, Sendable {
        let title: String
        let subreddit: String
        let score: Double
        var id: String { title + subreddit }
    }

    struct MonthMood: Identifiable, Sendable {
        let month: Date
        let average: Double
        let count: Int
        var id: Date { month }
    }

    struct Share: Identifiable, Sendable {
        let name: String
        let count: Int
        var id: String { name }
    }

    let titleCount: Int
    /// From -1 (very negative) to 1 (very positive).
    let averageMood: Double
    let moodByMonth: [MonthMood]
    let mostPositive: [ScoredTitle]
    let mostNegative: [ScoredTitle]
    let languages: [Share]
    let emoji: [Share]
    let averageWords: Double
    let questionShare: Double
    let exclamationShare: Double
    /// The share of titles with a word in capitals, like "WOW".
    let shoutingShare: Double
    let emojiShare: Double

    @concurrent
    static func analyze(_ profile: RedditProfile) async -> TitleLanguageAnalysis {
        TitleLanguageAnalysis(profile: profile)
    }

    private init(profile: RedditProfile) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let posts = profile.links.compactMap(\.redditPost).filter { !$0.title.isEmpty }
        titleCount = posts.count

        let tagger = NLTagger(tagSchemes: [.sentimentScore])
        let recognizer = NLLanguageRecognizer()
        var scored: [ScoredTitle] = []
        var moodByMonth: [Date: (total: Double, count: Int)] = [:]
        var languageTally: [String: Int] = [:]
        var emojiTally: [String: Int] = [:]
        var words = 0
        var questions = 0
        var exclamations = 0
        var shouting = 0
        var withEmoji = 0

        for post in posts {
            let title = post.title
            tagger.string = title
            let (tag, _) = tagger.tag(at: title.startIndex, unit: .paragraph, scheme: .sentimentScore)
            let score = Double(tag?.rawValue ?? "0") ?? 0
            scored.append(ScoredTitle(title: title, subreddit: post.subreddit, score: score))
            if let created = post.created, let month = calendar.dateInterval(of: .month, for: created)?.start {
                let current = moodByMonth[month] ?? (0, 0)
                moodByMonth[month] = (current.total + score, current.count + 1)
            }

            recognizer.reset()
            recognizer.processString(title)
            if let language = recognizer.dominantLanguage, title.count > 12 {
                let name = Locale.current.localizedString(forLanguageCode: language.rawValue) ?? language.rawValue
                languageTally[name, default: 0] += 1
            }

            var hasEmoji = false
            for character in title where character.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
                emojiTally[String(character), default: 0] += 1
                hasEmoji = true
            }
            if hasEmoji { withEmoji += 1 }

            let titleWords = title.split(whereSeparator: \.isWhitespace)
            words += titleWords.count
            if title.contains("?") { questions += 1 }
            if title.contains("!") { exclamations += 1 }
            if titleWords.contains(where: { $0.count >= 3 && $0.allSatisfy(\.isUppercase) }) { shouting += 1 }
        }

        let count = Double(max(posts.count, 1))
        averageMood = scored.isEmpty ? 0 : scored.reduce(0) { $0 + $1.score } / Double(scored.count)
        self.moodByMonth = moodByMonth.map { MonthMood(month: $0.key, average: $0.value.total / Double($0.value.count), count: $0.value.count) }
            .sorted { $0.month < $1.month }
        let ranked = scored.sorted { $0.score > $1.score }
        mostPositive = Array(ranked.prefix(5).filter { $0.score > 0 })
        mostNegative = Array(ranked.reversed().prefix(5).filter { $0.score < 0 })
        languages = languageTally.sorted { $0.value > $1.value }.prefix(8).map { Share(name: $0.key, count: $0.value) }
        emoji = emojiTally.sorted { $0.value > $1.value }.prefix(16).map { Share(name: $0.key, count: $0.value) }
        averageWords = Double(words) / count
        questionShare = Double(questions) / count
        exclamationShare = Double(exclamations) / count
        shoutingShare = Double(shouting) / count
        emojiShare = Double(withEmoji) / count
    }

    var moodDescription: LocalizedStringResource {
        switch averageMood {
        case ..<(-0.25): "Mostly negative"
        case ..<(-0.05): "Leans negative"
        case ..<0.05: "Neutral"
        case ..<0.25: "Leans positive"
        default: "Mostly positive"
        }
    }
}
