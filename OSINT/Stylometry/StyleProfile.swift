import Foundation

/// How someone writes, measured from their comments: which small function words they lean on,
/// their character patterns, punctuation habits, and quirks. Authorship research uses these
/// because people rarely change them on purpose, even across accounts.
nonisolated struct StyleProfile: Identifiable, Sendable {
    let username: String
    let words: Int
    let comments: Int
    /// Relative frequency of each function word, in `StyleProfile.functionWords` order.
    let functionWords: [Double]
    /// Relative frequency of each character trigram.
    let trigrams: [String: Double]
    /// Named habits, each per 1,000 characters or as a ratio.
    let markers: [String: Double]

    var id: String { username }

    /// Enough text for the measurements to settle; below this, results are noisy.
    static let minimumWords = 1_500

    var isReliable: Bool { words >= Self.minimumWords }

    /// The most common English function words, the classic basis of Burrows' Delta.
    static let functionWords = [
        "the", "and", "to", "of", "a", "i", "in", "that", "it", "is", "you", "for", "but", "this", "with", "not", "be", "on",
        "have", "are", "was", "they", "just", "so", "if", "as", "or", "what", "my", "at", "like", "can", "do", "all", "would",
        "about", "there", "an", "people", "one", "me", "your", "no", "from", "get", "he", "we", "more", "think", "out", "it's",
        "don't", "because", "when", "even", "by", "really", "how", "will", "some", "i'm", "up", "only", "then", "their", "who",
        "also", "been", "were", "them", "than", "much", "which", "actually", "very", "though", "still", "lol", "yeah", "im",
        "dont", "well", "probably", "pretty", "literally", "maybe", "anyway", "honestly", "basically", "definitely"
    ]

    /// Human-readable names for the markers.
    static let markerNames: [String: LocalizedStringResource] = [
        "comma": "Commas", "period": "Full stops", "exclamation": "Exclamation marks", "question": "Question marks",
        "ellipsis": "Ellipses (…)", "semicolon": "Semicolons", "dash": "Dashes", "parenthesis": "Parentheses",
        "quote": "Quotation marks", "uppercase": "Capital letters", "allCaps": "WORDS IN CAPITALS", "lowercaseI": "Lowercase “i”",
        "noApostrophe": "Contractions without apostrophes (dont, im)", "emoji": "Emoji", "digits": "Digits",
        "doubleSpace": "Double spaces", "sentenceLength": "Words per sentence", "wordLength": "Letters per word",
        "vocabulary": "Vocabulary richness", "startsLowercase": "Sentences starting lowercase", "links": "Links"
    ]

    init(username: String, texts: [String]) {
        self.username = username
        comments = texts.count
        let text = texts.joined(separator: "\n")
        let characters = max(Double(text.count), 1)
        let tokens = text.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }.map { String($0).replacing("’", with: "'") }
        words = tokens.count
        let total = max(Double(tokens.count), 1)

        var counts: [String: Int] = [:]
        for token in tokens { counts[token, default: 0] += 1 }
        functionWords = Self.functionWords.map { Double(counts[$0] ?? 0) / total }

        var grams: [String: Int] = [:]
        let letters = Array(text.lowercased().filter { $0.isLetter || $0 == " " })
        if letters.count > 3 {
            for index in 0..<(letters.count - 2) {
                grams[String(letters[index..<(index + 3)]), default: 0] += 1
            }
        }
        let gramTotal = max(Double(grams.values.reduce(0, +)), 1)
        trigrams = grams.filter { $0.value > 1 }.mapValues { Double($0) / gramTotal }

        func per1000(_ count: Int) -> Double { Double(count) / characters * 1000 }
        func count(_ character: Character) -> Int { text.reduce(0) { $0 + ($1 == character ? 1 : 0) } }
        let sentences = text.split { $0 == "." || $0 == "!" || $0 == "?" || $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let rawWords = text.split { $0.isWhitespace }
        var markers: [String: Double] = [
            "comma": per1000(count(",")),
            "period": per1000(count(".")),
            "exclamation": per1000(count("!")),
            "question": per1000(count("?")),
            "ellipsis": per1000(text.ranges(of: "...").count + count("…")),
            "semicolon": per1000(count(";")),
            "dash": per1000(count("-") + count("—") + count("–")),
            "parenthesis": per1000(count("(")),
            "quote": per1000(count("\"") + count("“") + count("”")),
            "uppercase": Double(text.count { $0.isUppercase }) / characters,
            "allCaps": Double(rawWords.count { $0.count > 2 && $0.allSatisfy { $0.isUppercase || !$0.isLetter } && $0.contains { $0.isLetter } }) / max(Double(rawWords.count), 1) * 100,
            "lowercaseI": Double(rawWords.count { $0 == "i" }) / max(Double(rawWords.count { $0 == "i" || $0 == "I" }), 1),
            "noApostrophe": Double(["dont", "im", "cant", "wont", "didnt", "doesnt", "isnt", "thats", "youre", "ive"].reduce(0) { $0 + (counts[$1] ?? 0) }) / total * 1000,
            "emoji": per1000(text.unicodeScalars.count { $0.properties.isEmojiPresentation }),
            "digits": per1000(text.count { $0.isNumber }),
            "doubleSpace": per1000(text.ranges(of: "  ").count),
            "sentenceLength": sentences.isEmpty ? 0 : total / Double(sentences.count),
            "wordLength": tokens.isEmpty ? 0 : Double(tokens.reduce(0) { $0 + $1.count }) / total,
            "startsLowercase": sentences.isEmpty ? 0 : Double(sentences.count { $0.first?.isLowercase == true }) / Double(sentences.count),
            "links": per1000(text.ranges(of: "http").count)
        ]
        // Type-token ratio over a fixed sample, so longer histories aren't penalized.
        let sample = tokens.prefix(2_000)
        markers["vocabulary"] = sample.isEmpty ? 0 : Double(Set(sample).count) / Double(sample.count)
        self.markers = markers
    }
}

/// How alike two writing styles are, combining three standard measures.
nonisolated struct StyleComparison: Identifiable, Sendable {
    let first: String
    let second: String
    /// Burrows' Delta on function words: lower is more alike; around 1 is typical for strangers.
    let delta: Double
    /// Cosine similarity of character trigram profiles, 0–1.
    let trigramSimilarity: Double
    /// Similarity of punctuation and quirk markers, 0–1.
    let markerSimilarity: Double
    /// Markers both writers use unusually often or rarely compared with everyone else.
    let sharedQuirks: [String]

    var id: String { "\(first)|\(second)" }

    /// One 0–1 score: Delta mapped so 0.5 → ~0.8 and 1.2 → ~0.2, blended with the other two.
    var score: Double {
        let deltaScore = max(0, min(1, 1.2 - delta * 0.85))
        return deltaScore * 0.5 + trigramSimilarity * 0.3 + markerSimilarity * 0.2
    }

    var level: IntelConfidence {
        score >= 0.75 ? .high : score >= 0.6 ? .medium : .low
    }
}

nonisolated enum Stylometry {
    /// Compares every pair of profiles. Delta needs the group's spread, so it's computed together.
    static func compare(_ profiles: [StyleProfile]) -> (pairs: [StyleComparison], quirks: [String: [String]]) {
        guard profiles.count >= 2 else { return ([], [:]) }

        // Burrows' Delta: z-score each function word across the group, then average absolute differences.
        let featureCount = StyleProfile.functionWords.count
        var means = [Double](repeating: 0, count: featureCount)
        var deviations = [Double](repeating: 0, count: featureCount)
        for feature in 0..<featureCount {
            let values = profiles.map { $0.functionWords[feature] }
            let mean = values.reduce(0, +) / Double(values.count)
            means[feature] = mean
            deviations[feature] = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
        }
        let z = profiles.map { profile in
            (0..<featureCount).map { deviations[$0] > 0 ? (profile.functionWords[$0] - means[$0]) / deviations[$0] : 0 }
        }

        // Markers are z-scored the same way, so quirks stand out against the group.
        let markerKeys = Array(StyleProfile.markerNames.keys).sorted()
        var markerZ: [[Double]] = profiles.map { _ in [] }
        for key in markerKeys {
            let values = profiles.map { $0.markers[key] ?? 0 }
            let mean = values.reduce(0, +) / Double(values.count)
            let deviation = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
            for index in profiles.indices {
                markerZ[index].append(deviation > 0 ? (values[index] - mean) / deviation : 0)
            }
        }
        var quirks: [String: [String]] = [:]
        for (index, profile) in profiles.enumerated() {
            quirks[profile.username] = zip(markerKeys, markerZ[index]).filter { abs($0.1) >= 1.5 }.sorted { abs($0.1) > abs($1.1) }.map { key, value in
                "\(value > 0 ? "↑" : "↓") \(String(localized: StyleProfile.markerNames[key] ?? "\(key)"))"
            }
        }

        var pairs: [StyleComparison] = []
        for first in profiles.indices {
            for second in profiles.indices where second > first {
                let delta = zip(z[first], z[second]).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(featureCount)
                let markerDistance = zip(markerZ[first], markerZ[second]).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(max(markerKeys.count, 1))
                let shared = zip(markerKeys, zip(markerZ[first], markerZ[second]))
                    .filter { abs($0.1.0) >= 1.2 && abs($0.1.1) >= 1.2 && ($0.1.0 > 0) == ($0.1.1 > 0) }
                    .map { key, values in "\(values.0 > 0 ? "↑" : "↓") \(String(localized: StyleProfile.markerNames[key] ?? "\(key)"))" }
                pairs.append(StyleComparison(
                    first: profiles[first].username,
                    second: profiles[second].username,
                    delta: delta,
                    trigramSimilarity: cosine(profiles[first].trigrams, profiles[second].trigrams),
                    markerSimilarity: max(0, 1 - markerDistance / 2),
                    sharedQuirks: shared
                ))
            }
        }
        return (pairs.sorted { $0.score > $1.score }, quirks)
    }

    static func cosine(_ a: [String: Double], _ b: [String: Double]) -> Double {
        let dot = a.reduce(0) { $0 + $1.value * (b[$1.key] ?? 0) }
        let normA = a.values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let normB = b.values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return normA > 0 && normB > 0 ? dot / (normA * normB) : 0
    }
}
