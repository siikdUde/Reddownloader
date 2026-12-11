import Foundation

/// A complete, self-contained HTML report on one account, drawing on everything the app knows:
/// profile statistics, rhythm and forecast, archived comments, linked domains, coordination with
/// other saved accounts, takedowns, research notes, and evidence fingerprints, with a methodology
/// appendix describing every source.
nonisolated struct InvestigationReport: Sendable {
    struct Sections: Hashable, Sendable {
        var overview = true
        var activity = true
        var forecast = true
        var comments = true
        var domains = true
        var coordination = true
        var takedowns = true
        var notes = true
        var evidence = true
    }

    /// Everything gathered before writing, so building the HTML is a pure function.
    struct Inputs: Sendable {
        let username: String
        let intel: ProfileIntel
        let dates: [Date]
        let takedowns: [(title: String, subreddit: String, date: Date?, visibility: String)]
        let comments: [ArchivedComment]?
        let domains: [(domain: String, links: Int, registered: Date?, registrar: String?)]
        let coordination: [CoordinationAnalysis.Pair]
        let notes: [ResearchEntry]
        let packages: [EvidencePackage]
        let cases: [String]
        let examiner: String
        let scannedArchive: Bool
    }

    static func html(_ inputs: Inputs, sections: Sections, now: Date = .now) -> String {
        let iso = Date.ISO8601FormatStyle()
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        func esc(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
        }
        func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
        func row(_ name: String, _ value: String) -> String { "<tr><th>\(esc(name))</th><td>\(esc(value))</td></tr>" }

        let intel = inputs.intel
        var body: [String] = []
        body.append("""
        <header><h1>Investigation Report: u/\(esc(inputs.username))</h1>
        <p class="meta">Generated \(iso.format(now)) UTC\(inputs.examiner.isEmpty ? "" : " by \(esc(inputs.examiner))")\(inputs.cases.isEmpty ? "" : " · Cases: \(esc(inputs.cases.joined(separator: ", ")))")</p></header>
        <nav>\(sectionLinks(sections, inputs: inputs))</nav>
        """)

        if sections.overview {
            var rows = [
                row("Items analysed", "\(intel.total) (\(intel.postCount) posts, \(intel.commentCount) comments with media)"),
                row("First seen", intel.firstSeen.map { day.format($0) } ?? "—"),
                row("Last seen", intel.lastSeen.map { day.format($0) } ?? "—"),
                row("Active days", "\(intel.activeDays)"),
                row("Communities", "\(intel.communityCount); top three hold \(percent(intel.topThreeShare)) of activity"),
                row("Weekend share", percent(intel.weekendShare)),
                row("Deleted / removed / hidden", "\(percent(intel.deletedShare)) / \(percent(intel.removedShare)) / \(percent(intel.hiddenShare))"),
                row("Video share", percent(intel.videoShare))
            ]
            if let offset = intel.estimatedUTCOffset {
                rows.append(row("Estimated time zone", "UTC\(offset >= 0 ? "+" : "")\(offset) (\(String(localized: intel.timeZoneConfidence.title).lowercased()))"))
            }
            if let median = intel.medianGapHours {
                rows.append(row("Typical gap between posts", "\(Int(median.rounded())) hours"))
            }
            body.append("<section id=\"overview\"><h2>Overview</h2><table>\(rows.joined())</table>")
            if !intel.communities.isEmpty {
                body.append("<h3>Communities</h3><table><tr><th>Community</th><th>Items</th><th>First</th><th>Last</th></tr>")
                for community in intel.communities.prefix(20) {
                    body.append("<tr><td>r/\(esc(community.name))</td><td>\(community.count)</td><td>\(day.format(community.first))</td><td>\(day.format(community.last))</td></tr>")
                }
                body.append("</table>")
            }
            if !intel.keywords.isEmpty {
                body.append("<h3>Recurring title words</h3><p>\(intel.keywords.prefix(30).map { "\(esc($0.word)) (\($0.count))" }.joined(separator: ", "))</p>")
            }
            body.append("</section>")
        }

        if sections.activity {
            var monthly: [Date: Int] = [:]
            var hourly = Array(repeating: 0, count: 24)
            for date in inputs.dates {
                if let month = Calendar.current.dateInterval(of: .month, for: date)?.start { monthly[month, default: 0] += 1 }
                hourly[Calendar.current.component(.hour, from: date)] += 1
            }
            let months = monthly.sorted { $0.key < $1.key }
            body.append("<section id=\"activity\"><h2>Activity</h2><h3>Per month</h3>")
            body.append(barChart(months.map { (Date.FormatStyle().year().month(.abbreviated).format($0.key), $0.value) }))
            body.append("<h3>By hour of day (report time zone)</h3>")
            body.append(barChart(hourly.enumerated().map { (String($0.offset), $0.element) }))
            body.append("</section>")
        }

        if sections.forecast, inputs.dates.count >= 2 {
            let forecast = PostingForecast.make(dates: inputs.dates, now: now)
            body.append("<section id=\"forecast\"><h2>Posting Forecast</h2><table>")
            body.append(row("Chance of a post in the next 24 hours", percent(forecast.chanceNext24Hours)))
            body.append(row("Expected posts in the next 7 days", forecast.expectedNextWeek.formatted(.number.precision(.fractionLength(1)))))
            body.append(row("Recent pace", "\(forecast.postsPerWeek.formatted(.number.precision(.fractionLength(1)))) a week"))
            if let percentile = forecast.silencePercentile {
                body.append(row("Current silence", "longer than \(percent(percentile)) of past gaps"))
            }
            body.append(row("Model confidence", String(localized: forecast.confidence.title)))
            body.append("</table>")
            if !forecast.windows.isEmpty {
                body.append("<h3>Likeliest windows</h3><ul>")
                for window in forecast.windows {
                    body.append("<li>\(esc(window.start.formatted(.dateTime.weekday(.wide).month().day().hour().minute()))) – \(esc(window.end.formatted(date: .omitted, time: .shortened))): \(percent(window.probability))</li>")
                }
                body.append("</ul>")
            }
            body.append("</section>")
        }

        if sections.comments, let comments = inputs.comments, !comments.isEmpty {
            let study = CommentStudy(comments)
            body.append("<section id=\"comments\"><h2>Archived Comments</h2><table>")
            body.append(row("Comments", "\(comments.count), \(study.first.map { day.format($0) } ?? "?") – \(study.last.map { day.format($0) } ?? "?")"))
            body.append(row("Replies to other comments", percent(study.replyShare)))
            body.append(row("Gone before archiving", "\(study.removedCount)"))
            body.append(row("Average length", "\(Int(study.averageLength)) characters"))
            body.append("</table><h3>Where they comment</h3><p>\(study.communities.prefix(15).map { "r/\(esc($0.name)) (\($0.count))" }.joined(separator: ", "))</p>")
            body.append("<h3>Recurring words</h3><p>\(study.keywords.prefix(30).map { "\(esc($0.name)) (\($0.count))" }.joined(separator: ", "))</p></section>")
        }

        if sections.domains, !inputs.domains.isEmpty {
            body.append("<section id=\"domains\"><h2>Linked Domains</h2><table><tr><th>Domain</th><th>Links</th><th>Registered</th><th>Registrar</th></tr>")
            for domain in inputs.domains.prefix(40) {
                let young = domain.registered.map { now.timeIntervalSince($0) < DomainRecord.youngDays * 86_400 } ?? false
                body.append("<tr\(young ? " class=\"flag\"" : "")><td>\(esc(domain.domain))</td><td>\(domain.links)</td><td>\(domain.registered.map { day.format($0) } ?? "—")</td><td>\(esc(domain.registrar ?? "—"))</td></tr>")
            }
            body.append("</table><p class=\"note\">Highlighted domains were registered less than a year ago.</p></section>")
        }

        if sections.coordination {
            body.append("<section id=\"coordination\"><h2>Coordination with Other Saved Accounts</h2>")
            if inputs.coordination.isEmpty {
                body.append("<p>No meaningful links to other saved accounts.</p>")
            } else {
                body.append("<table><tr><th>Account</th><th>Same titles</th><th>Posts in sync</th><th>Shared communities</th><th>Level</th></tr>")
                for pair in inputs.coordination.prefix(20) {
                    let other = pair.first == inputs.username.lowercased() ? pair.second : pair.first
                    body.append("<tr><td>u/\(esc(other))</td><td>\(pair.titles.count)</td><td>\(pair.synced.count)</td><td>\(pair.sharedCommunities)</td><td>\(esc(String(localized: pair.level.title)))</td></tr>")
                }
                body.append("</table><p class=\"note\">Signals are leads for review, not proof of coordination.</p>")
            }
            body.append("</section>")
        }

        if sections.takedowns, !inputs.takedowns.isEmpty {
            body.append("<section id=\"takedowns\"><h2>Deleted, Removed, and Hidden Posts</h2><table><tr><th>Date</th><th>Community</th><th>Status</th><th>Title</th></tr>")
            for post in inputs.takedowns.prefix(200) {
                body.append("<tr><td>\(post.date.map { day.format($0) } ?? "—")</td><td>r/\(esc(post.subreddit))</td><td>\(esc(post.visibility))</td><td>\(esc(post.title))</td></tr>")
            }
            body.append("</table></section>")
        }

        if sections.notes, !inputs.notes.isEmpty {
            body.append("<section id=\"notes\"><h2>Research Notes</h2>")
            for note in inputs.notes.sorted(by: { $0.date < $1.date }) {
                body.append("<div class=\"entry\"><div class=\"meta\">\(iso.format(note.date)) · \(esc(String(localized: note.kind.title)))</div><b>\(esc(note.title))</b>")
                if !note.body.isEmpty { body.append("<p>\(esc(note.body))</p>") }
                if let url = note.url { body.append("<div class=\"meta\">Source: \(esc(url.absoluteString))\(note.archivedURL.map { " · archived: \(esc($0.absoluteString))" } ?? "")</div>") }
                body.append("</div>")
            }
            body.append("</section>")
        }

        if sections.evidence, !inputs.packages.isEmpty {
            body.append("<section id=\"evidence\"><h2>Evidence Packages</h2><table><tr><th>Created (UTC)</th><th>Files</th><th>Examiner</th><th>Archive SHA-256</th></tr>")
            for package in inputs.packages {
                let manifest = package.manifest
                body.append("<tr><td>\(iso.format(manifest.created))</td><td>\(manifest.files.count)</td><td>\(esc(manifest.custody.examiner))</td><td class=\"mono\">\(esc(manifest.archive?.sha256 ?? "—"))</td></tr>")
            }
            body.append("</table></section>")
        }

        body.append("""
        <section id="method"><h2>Methodology and Sources</h2><ul>
        <li><b>Reddit profile</b>: read from the public profile page\(inputs.scannedArchive ? ", merged with the Arctic Shift archive of Reddit, which keeps posts later deleted or removed" : "").</li>
        <li><b>Archived comments</b>: Arctic Shift comment archive (arctic-shift.photon-reddit.com), captured near the time of writing.</li>
        <li><b>Domain records</b>: public RDAP registration data via rdap.org.</li>
        <li><b>Forecast</b>: recency-weighted hour-of-week model (60-day half-life) treated as a Poisson process; indicative only.</li>
        <li><b>Coordination</b>: identical normalized titles within 72 hours and posts to the same community within 10 minutes, compared across all accounts saved in this app.</li>
        <li><b>Times</b>: UTC unless marked as the report's local time zone (\(esc(TimeZone.current.identifier))).</li>
        <li><b>Limitations</b>: archives miss some content; activity patterns describe behavior, not identity; findings should be corroborated independently.</li>
        </ul></section>
        """)

        return """
        <!doctype html><html lang="en"><head><meta charset="utf-8"><title>Investigation Report: u/\(esc(inputs.username))</title>
        <style>
        body{font:14px -apple-system,Helvetica,sans-serif;max-width:960px;margin:32px auto;padding:0 20px;color:#1d1d1f}
        h1{font-size:28px;margin-bottom:4px}h2{border-bottom:2px solid #ff4500;padding-bottom:4px;margin-top:36px}
        table{border-collapse:collapse;width:100%;margin:8px 0}th,td{text-align:left;padding:5px 8px;border-bottom:1px solid #e5e5e5;vertical-align:top}
        th{width:32%;color:#555;font-weight:600}.meta{color:#777;font-size:12px}.note{color:#777;font-size:12px}
        nav{display:flex;flex-wrap:wrap;gap:8px;margin:16px 0}nav a{background:#f2f2f7;border-radius:12px;padding:3px 10px;color:#1d1d1f;text-decoration:none;font-size:12px}
        .flag td{background:#fff4e5}.mono{font-family:ui-monospace,Menlo,monospace;font-size:11px;word-break:break-all}
        .entry{border-left:3px solid #ddd;padding:4px 10px;margin:8px 0}svg{width:100%;height:auto}
        @media print{nav{display:none}h2{break-after:avoid}table{break-inside:auto}}
        </style></head><body>
        \(body.joined(separator: "\n"))
        </body></html>
        """
    }

    private static func sectionLinks(_ sections: Sections, inputs: Inputs) -> String {
        var links: [(String, String)] = []
        if sections.overview { links.append(("overview", "Overview")) }
        if sections.activity { links.append(("activity", "Activity")) }
        if sections.forecast { links.append(("forecast", "Forecast")) }
        if sections.comments, inputs.comments?.isEmpty == false { links.append(("comments", "Comments")) }
        if sections.domains, !inputs.domains.isEmpty { links.append(("domains", "Domains")) }
        if sections.coordination { links.append(("coordination", "Coordination")) }
        if sections.takedowns, !inputs.takedowns.isEmpty { links.append(("takedowns", "Takedowns")) }
        if sections.notes, !inputs.notes.isEmpty { links.append(("notes", "Notes")) }
        if sections.evidence, !inputs.packages.isEmpty { links.append(("evidence", "Evidence")) }
        links.append(("method", "Methodology"))
        return links.map { "<a href=\"#\($0.0)\">\($0.1)</a>" }.joined()
    }

    /// A simple inline SVG bar chart, so the report needs no scripts or images.
    static func barChart(_ bars: [(label: String, value: Int)]) -> String {
        guard !bars.isEmpty else { return "<p class=\"note\">No data.</p>" }
        let width = 900.0, height = 160.0, bottom = 24.0
        let maximum = Double(max(bars.map(\.value).max() ?? 1, 1))
        let slot = width / Double(bars.count)
        let every = max(1, bars.count / 12)
        var parts = ["<svg viewBox=\"0 0 \(Int(width)) \(Int(height + bottom))\" xmlns=\"http://www.w3.org/2000/svg\">"]
        for (index, bar) in bars.enumerated() {
            let barHeight = Double(bar.value) / maximum * height
            let x = Double(index) * slot
            parts.append("<rect x=\"\(x + slot * 0.1)\" y=\"\(height - barHeight)\" width=\"\(slot * 0.8)\" height=\"\(barHeight)\" fill=\"#ff4500\"><title>\(bar.label): \(bar.value)</title></rect>")
            if index % every == 0 {
                parts.append("<text x=\"\(x + slot / 2)\" y=\"\(height + 16)\" font-size=\"10\" text-anchor=\"middle\" fill=\"#777\">\(bar.label)</text>")
            }
        }
        parts.append("</svg>")
        return parts.joined()
    }
}
