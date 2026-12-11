import SwiftUI

/// The OSINT-style part of Insights: a grid of findings about the user's habits, a 24-hour
/// rhythm dial, when they joined each community, what they've taken down, and the words they use.
struct BehaviorProfileSection: View {
    let intel: ProfileIntel

    @AppStorage(AppPreferences.intelTimeZoneKey) private var timeZone = IntelTimeZone.mine

    private var offset: Int {
        timeZone.offset(estimated: intel.estimatedUTCOffset)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            header

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                tiles
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Theme.sourceCardWidth), spacing: Theme.cardSpacing, alignment: .top)],
                spacing: Theme.cardSpacing
            ) {
                InsightCard(title: "Daily Rhythm", systemImage: "clock.arrow.circlepath") {
                    RhythmDial(intel: intel, offset: offset)
                }
                InsightCard(title: "Digital Footprint", systemImage: "shoeprints.fill") {
                    FootprintGauges(intel: intel)
                }
            }

            if !intel.dailyCounts.isEmpty {
                InsightCard(title: "Activity Calendar", systemImage: "calendar") {
                    ActivityCalendar(dailyCounts: intel.dailyCounts)
                }
            }

            if !intel.communities.isEmpty {
                InsightCard(title: "Community Timeline", systemImage: "calendar.day.timeline.left") {
                    CommunityTimeline(communities: intel.communities)
                }
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Theme.sourceCardWidth), spacing: Theme.cardSpacing, alignment: .top)],
                spacing: Theme.cardSpacing
            ) {
                if !intel.keywords.isEmpty {
                    InsightCard(title: "Title Keywords", systemImage: "text.word.spacing") {
                        KeywordCloud(keywords: intel.keywords)
                    }
                }
                if !intel.hosts.isEmpty {
                    InsightCard(title: "Where Media Is Hosted", systemImage: "server.rack") {
                        RankedBarChart(items: intel.hosts.map { (name: $0.host, count: $0.count) }, tint: .teal)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Behavior Profile", systemImage: "person.badge.shield.checkmark")
                    .font(.title2)
                    .bold()
                Text("Estimates from public posting times and metadata. Treat them as clues, not facts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Times in", selection: $timeZone) {
                ForEach(IntelTimeZone.allCases) { zone in
                    Text(zone.title).tag(zone)
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Which clock to show the rhythm dial and sleep window in")
        }
    }

    @ViewBuilder
    private var tiles: some View {
        if let estimated = intel.estimatedUTCOffset {
            IntelTile(
                title: "Likely Time Zone",
                value: IntelFormat.offset(estimated),
                detail: String(localized: intel.timeZoneConfidence.title),
                systemImage: "globe.americas.fill",
                tint: intel.timeZoneConfidence.tint,
                explanation: "Finds the six hours a day they almost never post, assumes that’s when they sleep, and centers it on 4 AM. A clearer quiet stretch and more posts give more confidence.",
                meter: Double(intel.timeZoneConfidence.level) / 3
            )
        }
        if let quiet = intel.quietWindow {
            IntelTile(
                title: "Quiet Hours",
                value: "\(IntelFormat.hour(quiet.startHourUTC + offset))–\(IntelFormat.hour(quiet.startHourUTC + quiet.length + offset))",
                detail: String(localized: "\(IntelFormat.percent(quiet.share)) of posts"),
                systemImage: "moon.zzz.fill",
                tint: .indigo,
                explanation: "The six hours in a row with the fewest posts, shown in the time zone picked above."
            )
        }
        if let streak = intel.longestStreak, streak.days > 1 {
            IntelTile(
                title: "Longest Streak",
                value: String(localized: "\(streak.days) days"),
                detail: "\(IntelFormat.day(streak.start)) – \(IntelFormat.day(streak.end))",
                systemImage: "flame.fill",
                tint: .orange,
                explanation: "The most days in a row with at least one post, counted in UTC."
            )
        }
        if let silence = intel.longestSilence, silence.days > 0 {
            IntelTile(
                title: "Longest Silence",
                value: String(localized: "\(silence.days) days"),
                detail: "\(IntelFormat.day(silence.start)) – \(IntelFormat.day(silence.end))",
                systemImage: "pause.circle.fill",
                tint: .gray,
                explanation: "The longest gap between two posts. Long silences can mark a break, a new account, or deleted history."
            )
        }
        if let gap = intel.medianGapHours {
            IntelTile(
                title: "Typical Gap",
                value: IntelFormat.duration(hours: gap),
                detail: String(localized: "\(intel.activeDays) active days"),
                systemImage: "metronome.fill",
                tint: .mint,
                explanation: "The median time between one post and the next. Half the gaps are shorter than this."
            )
        }
        IntelTile(
            title: "Weekend Posting",
            value: IntelFormat.percent(intel.weekendShare),
            detail: String(localized: "29% if spread evenly"),
            systemImage: "sun.max.fill",
            tint: .yellow,
            explanation: "The share of posts made on Saturday or Sunday, UTC. Well above 29% suggests a weekday job or school; well below suggests posting from work.",
            meter: intel.weekendShare
        )
        IntelTile(
            title: "Communities",
            value: intel.communityCount.formatted(),
            detail: String(localized: intel.focusDescription),
            systemImage: "person.3.fill",
            explanation: "How many subreddits they’ve posted in, and how evenly their posts are spread across them. The meter fills as they spread out.",
            meter: intel.diversity
        )
        IntelTile(
            title: "Top 3 Share",
            value: IntelFormat.percent(intel.topThreeShare),
            detail: String(localized: "of posts in 3 subreddits"),
            systemImage: "chart.pie.fill",
            tint: .pink,
            explanation: "How much of their activity goes to their three favorite subreddits.",
            meter: intel.topThreeShare
        )
        if let trend = intel.recentTrend {
            IntelTile(
                title: "Recent Trend",
                value: trend.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())),
                detail: String(localized: "last 90 days vs the 90 before"),
                systemImage: trend >= 0 ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill",
                tint: trend >= 0 ? .green : .red,
                explanation: "Compares posts in the last 90 days with the 90 days before that, to show whether they’re getting more or less active."
            )
        }
        IntelTile(
            title: "Video Share",
            value: IntelFormat.percent(intel.videoShare),
            detail: String(localized: "\(intel.postCount) posts · \(intel.commentCount) comments"),
            systemImage: "play.rectangle.fill",
            tint: .purple,
            explanation: "The share of media that’s a video or animation rather than a still image.",
            meter: intel.videoShare
        )
        if intel.averageTitleLength > 0 {
            IntelTile(
                title: "Title Length",
                value: String(localized: "\(Int(intel.averageTitleLength)) chars"),
                detail: String(localized: "on average"),
                systemImage: "textformat.size",
                tint: .cyan,
                explanation: "How long their post titles usually are. Very short titles are typical of image subreddits; long ones of discussion."
            )
        }
    }
}

#Preview {
    ScrollView {
        BehaviorProfileSection(intel: ProfileIntel(profile: .sample))
            .padding()
    }
    .frame(width: 760, height: 1200)
}
