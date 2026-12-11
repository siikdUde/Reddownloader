import Charts
import SwiftUI

/// Builds a multi-page PDF about a profile: a cover with the key findings, charts of activity and
/// rhythm, the investigation results, and contact sheets of the downloaded images.
@MainActor
enum DossierPDFRenderer {
    private static let sheetColumns = 4
    private static let sheetRows = 5

    static func render(profile: RedditProfile, files: [URL], to output: URL) async throws {
        let stats = ProfileStats(profile: profile)
        let (intel, forensics) = await analyze(profile)
        let username = profile.username
        let images = files.filter { !LocalImageLoader.isVideo($0) }

        var pages: [AnyView] = []
        pages.append(AnyView(DossierPage(username: username, title: String(localized: "Overview"), number: 1) {
            cover(stats: stats, intel: intel, forensics: forensics, username: username)
        }))
        pages.append(AnyView(DossierPage(username: username, title: String(localized: "Activity"), number: 2) {
            activity(stats: stats, intel: intel)
        }))
        pages.append(AnyView(DossierPage(username: username, title: String(localized: "Investigation"), number: 3) {
            investigation(intel: intel, forensics: forensics)
        }))

        // Contact sheets: thumbnails are decoded first, since the renderer can't wait on loading.
        let perSheet = sheetColumns * sheetRows
        for (sheetIndex, start) in stride(from: 0, to: min(images.count, perSheet * 8), by: perSheet).enumerated() {
            let batch = Array(images[start..<min(start + perSheet, images.count)])
            let thumbnails = await thumbnails(for: batch)
            pages.append(AnyView(DossierPage(username: username, title: String(localized: "Contact Sheet \(sheetIndex + 1)"), number: pages.count + 1) {
                contactSheet(batch, thumbnails: thumbnails)
            }))
        }

        var box = CGRect(origin: .zero, size: DossierPage<EmptyView>.size)
        guard let context = CGContext(output as CFURL, mediaBox: &box, [
            kCGPDFContextTitle: "u/\(username) dossier",
            kCGPDFContextCreator: "Reddownloader"
        ] as CFDictionary) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for page in pages {
            let renderer = ImageRenderer(content: page)
            renderer.proposedSize = ProposedViewSize(DossierPage<EmptyView>.size)
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
    }

    @concurrent
    private static func analyze(_ profile: RedditProfile) async -> (ProfileIntel, ProfileForensics) {
        (ProfileIntel(profile: profile), ProfileForensics(profile: profile))
    }

    private static func thumbnails(for files: [URL]) async -> [URL: CGImage] {
        var result: [URL: CGImage] = [:]
        for file in files {
            if let image = await LocalImageLoader.image(for: file, maxPixelSize: 300) {
                result[file] = image
            }
        }
        return result
    }

    // MARK: - Pages

    private static func cover(stats: ProfileStats, intel: ProfileIntel, forensics: ProfileForensics, username: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("u/\(username)")
                .font(.largeTitle)
                .bold()
            Text("Profile dossier: activity, behavior, and investigation findings from public and archived posts. Behavioral findings are estimates.")
                .foregroundStyle(.secondary)

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    DossierFact(title: "Media posts", value: intel.postCount.formatted())
                    DossierFact(title: "Comments", value: intel.commentCount.formatted())
                    DossierFact(title: "Communities", value: intel.communityCount.formatted())
                }
                GridRow {
                    DossierFact(title: "First seen", value: intel.firstSeen.map(IntelFormat.day) ?? "–")
                    DossierFact(title: "Last seen", value: intel.lastSeen.map(IntelFormat.day) ?? "–")
                    DossierFact(title: "Active days", value: intel.activeDays.formatted())
                }
                GridRow {
                    DossierFact(title: "Likely time zone", value: intel.estimatedUTCOffset.map(IntelFormat.offset) ?? "–")
                    DossierFact(title: "Still up", value: IntelFormat.percent(intel.survivalShare))
                    DossierFact(title: "Automation score", value: "\(forensics.automation.score)/100")
                }
            }

            Text("Top Communities")
                .font(.headline)
            SubredditChart(stats: stats, limit: 8, animatesIn: false)
        }
    }

    private static func activity(stats: ProfileStats, intel: ProfileIntel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Posts per Month")
                .font(.headline)
            ActivityChart(stats: stats, animatesIn: false)
            Text("When They Post")
                .font(.headline)
            PostingHeatmap(stats: stats)
            Text("Posts by Hour (UTC)")
                .font(.headline)
            Chart(Array(intel.hourlyUTC.enumerated()), id: \.offset) { hour in
                BarMark(x: .value("Hour", hour.offset), y: .value("Posts", hour.element))
                    .foregroundStyle(Theme.redditTint.gradient)
            }
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                    AxisValueLabel {
                        if let hour = value.as(Int.self) {
                            Text(IntelFormat.hour(hour))
                        }
                    }
                }
            }
            .frame(height: 120)
        }
    }

    private static func investigation(intel: ProfileIntel, forensics: ProfileForensics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    DossierFact(title: "Hidden", value: IntelFormat.percent(intel.hiddenShare))
                    DossierFact(title: "Removed", value: IntelFormat.percent(intel.removedShare))
                    DossierFact(title: "Deleted", value: IntelFormat.percent(intel.deletedShare))
                }
                GridRow {
                    DossierFact(title: "Longest streak", value: intel.longestStreak.map { String(localized: "\($0.days) days") } ?? "–")
                    DossierFact(title: "Longest silence", value: intel.longestSilence.map { String(localized: "\($0.days) days") } ?? "–")
                    DossierFact(title: "Weekend posting", value: IntelFormat.percent(intel.weekendShare))
                }
            }

            Text("Account History")
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(forensics.events.prefix(18)) { event in
                    HStack(alignment: .firstTextBaseline) {
                        Text(IntelFormat.day(event.date))
                            .monospacedDigit()
                            .frame(width: 96, alignment: .leading)
                        Text(event.title)
                            .bold()
                        if let detail = event.detail {
                            Text(detail)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                }
            }

            if !forensics.takenDown.isEmpty {
                Text("Recently Taken Down")
                    .font(.headline)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(forensics.takenDown.prefix(14)) { post in
                        Text("\(post.created.map(IntelFormat.day) ?? "?") · \(String(localized: post.visibility.title)) · r/\(post.subreddit) · \(post.title)")
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private static func contactSheet(_ files: [URL], thumbnails: [URL: CGImage]) -> some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(Array(stride(from: 0, to: files.count, by: sheetColumns)), id: \.self) { rowStart in
                GridRow {
                    ForEach(files[rowStart..<min(rowStart + sheetColumns, files.count)], id: \.self) { file in
                        VStack(spacing: 2) {
                            Group {
                                if let image = thumbnails[file] {
                                    Image(decorative: image, scale: 1)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Color.gray.opacity(0.15)
                                }
                            }
                            .frame(width: 128, height: 104)
                            .clipShape(.rect(cornerRadius: 4))
                            Text(file.lastPathComponent)
                                .font(.system(size: 6))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(width: 128)
                        }
                    }
                }
            }
        }
    }
}
