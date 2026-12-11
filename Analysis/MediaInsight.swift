import Foundation

/// What on-device image analysis learned about a post's saved images: what's in them, any text
/// they contain, and how good the best one looks.
nonisolated struct MediaInsight: Hashable, Sendable {
    /// Things recognized in the images, most confident first, e.g. "dog", "beach".
    var labels: [String] = []

    /// Text read from the images, such as captions, memes, and screenshots.
    var text = ""

    /// The best image's aesthetics score, from -1 (least appealing) to 1 (most appealing).
    var bestScore: Float?

    /// Scores at or above this count as highlights. Vision puts typical good photos around 0.2–0.5.
    static let highlightThreshold: Float = 0.3

    /// Whether the post has a standout image worth surfacing.
    var isHighlight: Bool {
        (bestScore ?? -1) >= Self.highlightThreshold
    }

    func matches(_ query: String) -> Bool {
        labels.contains { $0.localizedStandardContains(query) } || text.localizedStandardContains(query)
    }

    /// Combines the findings from several images of the same post.
    mutating func merge(_ other: MediaInsight) {
        for label in other.labels where !labels.contains(label) {
            labels.append(label)
        }
        if !other.text.isEmpty {
            text = text.isEmpty ? other.text : text + "\n" + other.text
        }
        if let score = other.bestScore {
            bestScore = max(bestScore ?? score, score)
        }
    }
}
