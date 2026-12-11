import Foundation
import Observation

/// Holds the image analysis for the open job, so posts can be searched by what's in their
/// pictures and the best shots can be picked out.
@Observable
final class SmartSearchIndex {
    private(set) var insights: [PostLink.ID: MediaInsight] = [:]
    private(set) var isAnalyzing = false
    private(set) var analyzedCount = 0
    private(set) var totalCount = 0

    @ObservationIgnored private var task: Task<Void, Never>?

    /// Images are decoded in memory, so only a few posts are analyzed at once.
    private static let concurrentPosts = 3

    var hasInsights: Bool {
        !insights.isEmpty
    }

    var highlightCount: Int {
        insights.values.count(where: \.isHighlight)
    }

    var progress: Double {
        totalCount == 0 ? 0 : Double(analyzedCount) / Double(totalCount)
    }

    /// The most common things found across the job, for search suggestions.
    var topLabels: [String] {
        var tally: [String: Int] = [:]
        for insight in insights.values {
            for label in insight.labels {
                tally[label, default: 0] += 1
            }
        }
        return tally.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(12).map(\.key)
    }

    func insight(for id: PostLink.ID) -> MediaInsight? {
        insights[id]
    }

    /// Analyzes each post's files, replacing anything learned about those posts before.
    func analyze(_ filesByLink: [PostLink.ID: [URL]]) {
        task?.cancel()
        guard !filesByLink.isEmpty else { return }

        isAnalyzing = true
        analyzedCount = 0
        totalCount = filesByLink.count

        task = Task {
            await withTaskGroup(of: (PostLink.ID, MediaInsight).self) { group in
                var pending = filesByLink.makeIterator()

                for _ in 0..<Self.concurrentPosts {
                    guard let (id, files) = pending.next() else { break }
                    group.addTask { (id, await MediaAnalyzer.analyze(files)) }
                }

                while let (id, insight) = await group.next() {
                    guard !Task.isCancelled else {
                        group.cancelAll()
                        break
                    }
                    insights[id] = insight
                    analyzedCount += 1

                    if let (nextID, files) = pending.next() {
                        group.addTask { (nextID, await MediaAnalyzer.analyze(files)) }
                    }
                }
            }
            if !Task.isCancelled {
                isAnalyzing = false
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isAnalyzing = false
    }

    /// Forgets everything, e.g. when another job opens.
    func reset() {
        cancel()
        insights = [:]
        analyzedCount = 0
        totalCount = 0
    }
}
