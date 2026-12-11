import Foundation
import FoundationModels

/// Builds the prompt for a profile summary from its statistics and a sample of titles. The model
/// runs on device, so nothing about the profile leaves the device.
enum ProfileSummarizer {
    static let instructions = """
        You describe Reddit profiles for the person who downloaded them. Be neutral, concise, \
        and factual, based only on the statistics and titles given. Don't guess at personal \
        details such as age, location, or identity.
        """

    static func prompt(for stats: ProfileStats) -> String {
        let subreddits = stats.topSubreddits
            .map { "r/\($0.name) (\($0.count))" }
            .joined(separator: ", ")
        let dateRange = [stats.firstPost, stats.lastPost]
            .compactMap { $0?.formatted(date: .abbreviated, time: .omitted) }
            .joined(separator: " to ")
        let busiest = stats.busiestMonth.map {
            "\($0.month.formatted(.dateTime.month(.wide).year())) with \($0.count) posts"
        } ?? "unknown"
        let titles = stats.sampleTitles.map { "- \($0)" }.joined(separator: "\n")

        return """
            Profile: u/\(stats.username)
            Media posts: \(stats.totalPosts), from \(dateRange.isEmpty ? "unknown dates" : dateRange)
            Average per active month: \(stats.postsPerMonth.formatted(.number.precision(.fractionLength(1))))
            Busiest month: \(busiest)
            Top subreddits: \(subreddits.isEmpty ? "none" : subreddits)
            Recent titles:
            \(titles.isEmpty ? "(no titles)" : titles)
            """
    }

    /// A short explanation when the model can't run, or `nil` when it can.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            nil
        case .unavailable(.deviceNotEligible):
            String(localized: "This device doesn’t support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            String(localized: "Turn on Apple Intelligence in Settings to get summaries.")
        case .unavailable(.modelNotReady):
            String(localized: "Apple Intelligence is still getting ready. Try again in a little while.")
        case .unavailable:
            String(localized: "Apple Intelligence isn’t available right now.")
        }
    }
}
