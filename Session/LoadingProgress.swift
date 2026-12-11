import Foundation

/// Where a load has got to, so the loading screen can show each stage and a live count.
nonisolated struct LoadingProgress: Equatable, Sendable {
    /// The file name or `u/username` being loaded.
    let subject: String
    /// Every stage this load will go through, in order.
    let stages: [LoadingStage]
    let startedAt = Date.now

    private(set) var stage: LoadingStage
    private(set) var stageStartedAt = Date.now
    /// How many items the current stage has gone through so far, once it starts reporting.
    var count: Int?
    /// The final count of each finished stage.
    private(set) var finishedCounts: [LoadingStage: Int] = [:]

    init(subject: String, stages: [LoadingStage]) {
        self.subject = subject
        self.stages = stages.isEmpty ? [.profile] : stages
        stage = self.stages[0]
    }

    /// Finishes the current stage and moves on to `next`.
    mutating func begin(_ next: LoadingStage) {
        guard next != stage else { return }
        finishedCounts[stage] = count ?? 0
        stage = next
        stageStartedAt = .now
        count = nil
    }

    func isFinished(_ candidate: LoadingStage) -> Bool {
        guard let candidateIndex = stages.firstIndex(of: candidate),
              let currentIndex = stages.firstIndex(of: stage) else { return false }
        return candidateIndex < currentIndex
    }

    /// Items per second in the current stage, once there's enough to measure.
    func rate(at date: Date) -> Double? {
        guard let count, count > 0 else { return nil }
        let elapsed = date.timeIntervalSince(stageStartedAt)
        guard elapsed > 1 else { return nil }
        return Double(count) / elapsed
    }
}
