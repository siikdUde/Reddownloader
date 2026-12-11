import Foundation
import NaturalLanguage

/// Groups a user's comments by meaning, entirely on device: each comment becomes a sentence
/// embedding, k-means finds the topics, distinctive words name them, and a 2-D projection maps
/// how close topics sit to each other.
nonisolated struct TopicModel: Sendable {
    struct Topic: Identifiable, Sendable {
        let id: Int
        let label: String
        let keywords: [String]
        let size: Int
        /// Average sentiment from −1 (negative) to 1 (positive).
        let sentiment: Double
        let communities: [String]
        let examples: [ArchivedComment]
        let months: [(month: Date, count: Int)]
    }

    struct Point: Identifiable, Sendable {
        let id: String
        let x: Double
        let y: Double
        let topic: Int
    }

    let topics: [Topic]
    let points: [Point]
    let skipped: Int

    enum Failure: LocalizedError {
        case noEmbedding
        case tooFew

        var errorDescription: String? {
            switch self {
            case .noEmbedding: String(localized: "This device has no sentence model for the comments’ language.")
            case .tooFew: String(localized: "Topic mapping needs at least 30 comments with real text.")
            }
        }
    }

    static func build(_ comments: [ArchivedComment], topicCount requested: Int) throws -> TopicModel {
        let usable = comments.filter { !$0.isRemovedText && $0.body.split(separator: " ").count >= 5 }
        guard usable.count >= 30 else { throw Failure.tooFew }

        // The dominant language decides which embedding to use.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(usable.prefix(200).map(\.body).joined(separator: " "))
        let language = recognizer.dominantLanguage ?? .english
        guard let embedding = NLEmbedding.sentenceEmbedding(for: language) ?? NLEmbedding.sentenceEmbedding(for: .english) else {
            throw Failure.noEmbedding
        }

        // Long comments are trimmed; the opening carries most of the meaning.
        let sample = Array(usable.prefix(3_000))
        var vectors: [[Double]] = []
        var kept: [ArchivedComment] = []
        for comment in sample {
            if let vector = embedding.vector(for: String(comment.body.prefix(600))) {
                vectors.append(normalized(vector))
                kept.append(comment)
            }
        }
        guard kept.count >= 30 else { throw Failure.tooFew }

        let k = max(2, min(requested, kept.count / 8))
        let assignment = kMeans(vectors, k: k)
        let projected = project(vectors)

        // Words that are common in a topic but not elsewhere name it.
        let tokenized = kept.map { tokens($0.body) }
        var overall: [String: Int] = [:]
        for words in tokenized { for word in Set(words) { overall[word, default: 0] += 1 } }

        let tagger = NLTagger(tagSchemes: [.sentimentScore])
        var topics: [Topic] = []
        for cluster in 0..<k {
            let members = kept.indices.filter { assignment[$0] == cluster }
            guard !members.isEmpty else { continue }
            var inside: [String: Int] = [:]
            for index in members { for word in Set(tokenized[index]) { inside[word, default: 0] += 1 } }
            let keywords = inside
                .filter { $0.value >= 2 }
                .map { word, count -> (String, Double) in
                    let share = Double(count) / Double(members.count)
                    let elsewhere = Double((overall[word] ?? 0) - count + 1) / Double(kept.count - members.count + 1)
                    return (word, share * log(1 + share / elsewhere))
                }
                .sorted { $0.1 > $1.1 }
                .prefix(8)
                .map(\.0)

            var sentimentTotal = 0.0
            for index in members.prefix(200) {
                tagger.string = kept[index].body
                let (tag, _) = tagger.tag(at: kept[index].body.startIndex, unit: .paragraph, scheme: .sentimentScore)
                sentimentTotal += Double(tag?.rawValue ?? "0") ?? 0
            }

            var communities: [String: Int] = [:]
            var monthly: [Date: Int] = [:]
            for index in members {
                communities[kept[index].subreddit, default: 0] += 1
                if let month = Calendar.current.dateInterval(of: .month, for: kept[index].created)?.start {
                    monthly[month, default: 0] += 1
                }
            }
            // The examples closest to the middle of the topic represent it best.
            let center = centroid(members.map { vectors[$0] })
            let examples = members.sorted { dot(vectors[$0], center) > dot(vectors[$1], center) }.prefix(5).map { kept[$0] }

            topics.append(Topic(
                id: cluster,
                label: keywords.prefix(3).joined(separator: " · "),
                keywords: keywords,
                size: members.count,
                sentiment: sentimentTotal / Double(min(members.count, 200)),
                communities: communities.sorted { $0.value > $1.value }.prefix(4).map(\.key),
                examples: examples,
                months: monthly.sorted { $0.key < $1.key }.map { (month: $0.key, count: $0.value) }
            ))
        }
        let points = kept.indices.map { Point(id: kept[$0].id, x: projected[$0].0, y: projected[$0].1, topic: assignment[$0]) }
        return TopicModel(topics: topics.sorted { $0.size > $1.size }, points: points, skipped: comments.count - kept.count)
    }

    // MARK: - Math

    private static let stopWords: Set<String> = [
        "the", "and", "that", "this", "with", "you", "your", "are", "was", "but", "not", "have", "has", "just", "what", "from",
        "they", "there", "their", "them", "than", "then", "like", "been", "would", "could", "should", "about", "really", "think",
        "it's", "don't", "i'm", "that's", "can't", "doesn't", "didn't", "isn't", "you're", "they're", "will", "some", "more",
        "when", "which", "also", "even", "much", "very", "only", "into", "because", "people", "know", "thing", "things", "make",
        "going", "being", "other", "where", "here", "still", "those", "these", "every", "anything", "something", "actually"
    ]

    static func tokens(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init).filter { $0.count > 3 && !stopWords.contains($0) }
    }

    private static func normalized(_ vector: [Double]) -> [Double] {
        let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 ? vector.map { $0 / length } : vector
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }
    }

    private static func centroid(_ vectors: [[Double]]) -> [Double] {
        guard let first = vectors.first else { return [] }
        var sum = [Double](repeating: 0, count: first.count)
        for vector in vectors { for index in vector.indices { sum[index] += vector[index] } }
        return normalized(sum)
    }

    /// Spherical k-means with k-means++ seeding, so results are stable run to run.
    static func kMeans(_ vectors: [[Double]], k: Int, iterations: Int = 25) -> [Int] {
        var generator = SeededGenerator(seed: 42)
        var centers = [vectors[Int.random(in: 0..<vectors.count, using: &generator)]]
        while centers.count < k {
            let distances = vectors.map { vector in centers.map { 1 - dot(vector, $0) }.min() ?? 0 }
            let total = distances.reduce(0, +)
            var target = Double.random(in: 0..<max(total, .leastNonzeroMagnitude), using: &generator)
            var chosen = 0
            for (index, distance) in distances.enumerated() {
                target -= distance
                if target <= 0 { chosen = index; break }
            }
            centers.append(vectors[chosen])
        }
        var assignment = [Int](repeating: 0, count: vectors.count)
        for _ in 0..<iterations {
            var changed = false
            for (index, vector) in vectors.enumerated() {
                let best = centers.indices.max { dot(vector, centers[$0]) < dot(vector, centers[$1]) } ?? 0
                if assignment[index] != best { assignment[index] = best; changed = true }
            }
            for cluster in 0..<k {
                let members = vectors.indices.filter { assignment[$0] == cluster }.map { vectors[$0] }
                if !members.isEmpty { centers[cluster] = centroid(members) }
            }
            if !changed { break }
        }
        return assignment
    }

    /// The first two principal components, found by power iteration, for a 2-D map.
    static func project(_ vectors: [[Double]]) -> [(Double, Double)] {
        guard let dimension = vectors.first?.count, dimension > 0 else { return [] }
        let mean = (0..<dimension).map { d in vectors.reduce(0) { $0 + $1[d] } / Double(vectors.count) }
        let centered = vectors.map { zip($0, mean).map { $0 - $1 } }
        func component(excluding previous: [Double]?) -> [Double] {
            var generator = SeededGenerator(seed: previous == nil ? 7 : 11)
            var v = normalized((0..<dimension).map { _ in Double.random(in: -1...1, using: &generator) })
            for _ in 0..<40 {
                var next = [Double](repeating: 0, count: dimension)
                for row in centered {
                    let projection = dot(row, v)
                    for d in 0..<dimension { next[d] += projection * row[d] }
                }
                if let previous {
                    let overlap = dot(next, previous)
                    next = zip(next, previous).map { $0 - overlap * $1 }
                }
                v = normalized(next)
            }
            return v
        }
        let first = component(excluding: nil)
        let second = component(excluding: first)
        return centered.map { (dot($0, first), dot($0, second)) }
    }
}

/// A small deterministic random number generator (SplitMix64), so the same comments always map the same way.
nonisolated struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
