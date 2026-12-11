import Foundation

/// Writes a Markdown report of a Reddit profile's activity and Behavior Profile into its folder,
/// so the findings travel with the downloaded media.
nonisolated enum ProfileReportWriter {
    static func fileName(for username: String) -> String {
        "\(FolderNaming.sanitize(username))-profile-report.md"
    }

    /// Writes the report into `folder`, creating the folder if needed, and returns the file.
    @discardableResult
    static func write(profile: RedditProfile, to folder: URL, now: Date = .now) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: fileName(for: profile.username))
        try markdown(for: profile, now: now).write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    static func markdown(for profile: RedditProfile, now: Date = .now) -> String {
        let stats = ProfileStats(profile: profile)
        let intel = ProfileIntel(profile: profile, now: now)
        var lines: [String] = []

        func row(_ name: String, _ value: String) {
            lines.append("| \(name) | \(value) |")
        }

        lines.append("# u/\(profile.username)")
        lines.append("")
        lines.append("Generated \(now.formatted(date: .long, time: .shortened)) by Reddownloader from public posts and the Arctic Shift archive. Behavioral findings are estimates, not facts.")
        lines.append("")

        lines.append("## Overview")
        lines.append("")
        lines.append("| | |")
        lines.append("| --- | --- |")
        row("Media posts", "\(intel.postCount)")
        row("Comments with media", "\(intel.commentCount)")
        if let first = intel.firstSeen, let last = intel.lastSeen {
            row("First seen", IntelFormat.day(first))
            row("Last seen", IntelFormat.day(last))
        }
        row("Active days", "\(intel.activeDays)")
        row("Posts a month", stats.postsPerMonth.formatted(.number.precision(.fractionLength(1))))
        if let note = profile.accountNote {
            row("Account note", note)
        }
        lines.append("")

        lines.append("## Behavior Profile")
        lines.append("")
        lines.append("| Finding | Value |")
        lines.append("| --- | --- |")
        if let offset = intel.estimatedUTCOffset {
            row("Likely time zone", "\(IntelFormat.offset(offset)) (\(String(localized: intel.timeZoneConfidence.title).lowercased()))")
        }
        if let quiet = intel.quietWindow {
            row("Quiet hours (UTC)", "\(IntelFormat.hour(quiet.startHourUTC))–\(IntelFormat.hour(quiet.startHourUTC + quiet.length)), \(IntelFormat.percent(quiet.share)) of posts")
        }
        if let streak = intel.longestStreak {
            row("Longest streak", "\(streak.days) days (\(IntelFormat.day(streak.start)) – \(IntelFormat.day(streak.end)))")
        }
        if let silence = intel.longestSilence {
            row("Longest silence", "\(silence.days) days (\(IntelFormat.day(silence.start)) – \(IntelFormat.day(silence.end)))")
        }
        if let gap = intel.medianGapHours {
            row("Typical gap between posts", IntelFormat.duration(hours: gap))
        }
        row("Weekend posting", IntelFormat.percent(intel.weekendShare))
        row("Communities", "\(intel.communityCount) (\(String(localized: intel.focusDescription).lowercased()))")
        row("Share in top 3 communities", IntelFormat.percent(intel.topThreeShare))
        if let trend = intel.recentTrend {
            row("Last 90 days vs previous 90", trend.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())))
        }
        row("Video share", IntelFormat.percent(intel.videoShare))
        lines.append("")

        lines.append("## Posts by Hour (UTC)")
        lines.append("")
        let peak = max(intel.hourlyUTC.max() ?? 1, 1)
        lines.append("```")
        for (hour, count) in intel.hourlyUTC.enumerated() {
            let bar = String(repeating: "█", count: Int((Double(count) / Double(peak) * 30).rounded()))
            let label = FolderNaming.zeroPadded(hour, width: 2)
            lines.append("\(label):00 \(bar) \(count)")
        }
        lines.append("```")
        lines.append("")

        lines.append("## Digital Footprint")
        lines.append("")
        lines.append("| Status | Share of posts |")
        lines.append("| --- | --- |")
        row("Still up", IntelFormat.percent(intel.survivalShare))
        row("Hidden", IntelFormat.percent(intel.hiddenShare))
        row("Removed by moderators", IntelFormat.percent(intel.removedShare))
        row("Deleted by the user", IntelFormat.percent(intel.deletedShare))
        if let mostRemoved = intel.mostRemovedIn {
            lines.append("")
            lines.append("Most removals: r/\(mostRemoved.name) (\(mostRemoved.count)).")
        }
        lines.append("")

        if !intel.communities.isEmpty {
            lines.append("## Community Timeline")
            lines.append("")
            lines.append("| Community | Posts | First | Last |")
            lines.append("| --- | --- | --- | --- |")
            for community in intel.communities {
                lines.append("| r/\(community.name) | \(community.count) | \(IntelFormat.day(community.first)) | \(IntelFormat.day(community.last)) |")
            }
            lines.append("")
        }

        let forensics = ProfileForensics(profile: profile)

        lines.append("## Account History")
        lines.append("")
        for event in forensics.events {
            let when = if let end = event.endDate {
                "\(IntelFormat.day(event.date)) – \(IntelFormat.day(end))"
            } else if event.kind == .takedownWave {
                IntelFormat.month(event.date)
            } else {
                IntelFormat.day(event.date)
            }
            lines.append("- **\(when)**: \(String(localized: event.title))\(event.detail.map { " (\($0))" } ?? "")")
        }
        lines.append("")

        let automation = forensics.automation
        lines.append("## Automation & Spam Signals")
        lines.append("")
        lines.append("Score \(automation.score)/100: \(String(localized: automation.verdict)).")
        lines.append("")
        lines.append("| Signal | Strength |")
        lines.append("| --- | --- |")
        row("Evenly spaced posts", IntelFormat.percent(automation.regularity))
        row("Rapid-fire posts", IntelFormat.percent(automation.rapidFire))
        row("Same minute each hour", IntelFormat.percent(automation.minuteClustering))
        row("Reused titles", IntelFormat.percent(automation.repostShare))
        lines.append("")

        if !forensics.takenDown.isEmpty {
            lines.append("## Taken-Down Posts (\(forensics.takenDown.count))")
            lines.append("")
            lines.append("| Posted | Status | Community | Title |")
            lines.append("| --- | --- | --- | --- |")
            for post in forensics.takenDown {
                let title = post.title.replacing("|", with: "\\|")
                lines.append("| \(post.created.map(IntelFormat.day) ?? "?") | \(String(localized: post.visibility.title)) | r/\(post.subreddit) | \(title) |")
            }
            lines.append("")
        }

        if !intel.hosts.isEmpty {
            lines.append("## Media Hosts")
            lines.append("")
            lines.append(intel.hosts.map { "\($0.host) (\($0.count))" }.joined(separator: " · "))
            lines.append("")
        }

        if !intel.keywords.isEmpty {
            lines.append("## Title Keywords")
            lines.append("")
            lines.append(intel.keywords.map { "\($0.word) (\($0.count))" }.joined(separator: " · "))
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}
