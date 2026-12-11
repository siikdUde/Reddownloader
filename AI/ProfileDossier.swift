import Foundation

/// A plain-text briefing about a profile for a language model: its numbers, Behavior Profile,
/// Investigation findings, and as many post titles as the model's context can hold.
nonisolated enum ProfileDossier {
    static let analystInstructions = """
        You are an analyst helping someone understand a Reddit account they downloaded. \
        Answer only from the briefing below, and say when it doesn't contain the answer. \
        Be concise, use short paragraphs or bullet lists, and give numbers when you can. \
        Treat behavioral estimates as estimates. Don't guess at real-world identity, age, \
        location, or other personal details, and don't help find or contact the person.
        """

    /// Builds the briefing, keeping up to `titleLimit` titles, newest first.
    static func briefing(for profile: RedditProfile, titleLimit: Int) -> String {
        let stats = ProfileStats(profile: profile)
        let intel = ProfileIntel(profile: profile, keywordLimit: 25)
        let forensics = ProfileForensics(profile: profile)
        var lines: [String] = []

        lines.append("ACCOUNT u/\(profile.username)")
        lines.append("Media posts: \(intel.postCount); comments with media: \(intel.commentCount)")
        if let first = intel.firstSeen, let last = intel.lastSeen {
            lines.append("Active: \(IntelFormat.day(first)) to \(IntelFormat.day(last)); \(intel.activeDays) active days")
        }
        lines.append("Posts per active month: \(stats.postsPerMonth.formatted(.number.precision(.fractionLength(1))))")
        if let note = profile.accountNote {
            lines.append("Account note: \(note)")
        }

        lines.append("")
        lines.append("BEHAVIOR (UTC)")
        if let offset = intel.estimatedUTCOffset {
            lines.append("Estimated time zone: \(IntelFormat.offset(offset)), \(String(localized: intel.timeZoneConfidence.title).lowercased())")
        }
        lines.append("Posts by hour 00-23: \(intel.hourlyUTC.map(String.init).joined(separator: ","))")
        lines.append("Weekend share: \(IntelFormat.percent(intel.weekendShare))")
        if let streak = intel.longestStreak {
            lines.append("Longest streak: \(streak.days) days")
        }
        if let silence = intel.longestSilence {
            lines.append("Longest silence: \(silence.days) days (\(IntelFormat.day(silence.start)) to \(IntelFormat.day(silence.end)))")
        }
        if let trend = intel.recentTrend {
            lines.append("Last 90 days vs previous 90: \(trend.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())))")
        }

        lines.append("")
        lines.append("COMMUNITIES (\(intel.communityCount); top-3 share \(IntelFormat.percent(intel.topThreeShare)))")
        for community in intel.communities {
            lines.append("r/\(community.name): \(community.count) posts, \(IntelFormat.day(community.first)) to \(IntelFormat.day(community.last))")
        }

        lines.append("")
        lines.append("FOOTPRINT: still up \(IntelFormat.percent(intel.survivalShare)), hidden \(IntelFormat.percent(intel.hiddenShare)), removed \(IntelFormat.percent(intel.removedShare)), deleted \(IntelFormat.percent(intel.deletedShare))")
        let automation = forensics.automation
        lines.append("AUTOMATION SCORE: \(automation.score)/100 (\(String(localized: automation.verdict)))")
        if !intel.keywords.isEmpty {
            lines.append("TOP TITLE WORDS: \(intel.keywords.map { "\($0.word) (\($0.count))" }.joined(separator: ", "))")
        }
        if !forensics.events.isEmpty {
            lines.append("")
            lines.append("HISTORY")
            for event in forensics.events.prefix(30) {
                lines.append("\(IntelFormat.day(event.date)): \(String(localized: event.title))\(event.detail.map { " - \($0)" } ?? "")")
            }
        }

        let posts = profile.links.compactMap(\.redditPost)
        lines.append("")
        lines.append("POSTS (newest first; date | community | status | kind | title), showing \(min(titleLimit, posts.count)) of \(posts.count)")
        for post in posts.prefix(titleLimit) {
            let date = post.created.map(IntelFormat.day) ?? "?"
            let kind = post.kind == .comment ? "comment" : "post"
            lines.append("\(date) | r/\(post.subreddit) | \(post.visibility.rawValue) | \(kind) | \(post.title.prefix(140))")
        }
        return lines.joined(separator: "\n")
    }
}
