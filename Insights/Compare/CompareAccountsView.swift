import SwiftUI

/// Puts the open user side by side with another user loaded this session: shared communities,
/// matching daily rhythm and time zone, vocabulary, and whether they post on the same days.
struct CompareAccountsView: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var otherUsername: String?
    @State private var comparison: ProfileComparison?
    @State private var isRevealed = false

    private var others: [RedditProfile] {
        session.recentProfiles.filter { $0.username.lowercased() != session.profile?.username.lowercased() }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    picker

                    if let comparison {
                        header(comparison)
                            .staggeredEntrance(0)
                        InsightCard(title: "Measures", systemImage: "slider.horizontal.3") {
                            measures(comparison)
                        }
                        .staggeredEntrance(1)
                        InsightCard(title: "Daily Rhythm (UTC)", systemImage: "clock.arrow.2.circlepath") {
                            RhythmOverlayChart(comparison: comparison)
                        }
                        .staggeredEntrance(2)
                        if !comparison.sharedCommunities.isEmpty {
                            InsightCard(title: "Shared Communities (\(comparison.sharedCommunities.count))", systemImage: "person.3") {
                                FlowLayout(spacing: 6) {
                                    ForEach(comparison.sharedCommunities.prefix(40), id: \.self) { name in
                                        Text("r/\(name)")
                                            .font(.callout)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Theme.redditTint.opacity(0.14), in: .capsule)
                                    }
                                }
                            }
                            .staggeredEntrance(3)
                        }
                        notes(comparison)
                            .staggeredEntrance(4)
                    }
                }
                .padding()
                .id(otherUsername)
            }
            .navigationTitle("Compare Accounts")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm, action: close)
                }
            }
            .overlay {
                if others.isEmpty {
                    ContentUnavailableView(
                        "Load Another User",
                        systemImage: "person.2",
                        description: Text("Look up a second Reddit user, then come back to compare them with this one. Users loaded since the app opened are listed here.")
                    )
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 740, minHeight: 560, idealHeight: 760)
        #endif
        .task(id: otherUsername) {
            compare()
        }
    }

    private var picker: some View {
        Picker("Compare u/\(session.profile?.username ?? "") with", selection: $otherUsername) {
            Text("Choose a user").tag(String?.none)
            ForEach(others, id: \.username) { profile in
                Text("u/\(profile.username)").tag(String?.some(profile.username))
            }
        }
        .disabled(others.isEmpty)
        .onAppear {
            if otherUsername == nil {
                otherUsername = others.first?.username
            }
        }
    }

    private func header(_ comparison: ProfileComparison) -> some View {
        HStack(spacing: 20) {
            account(comparison.first, tint: Theme.redditTint)
            ZStack {
                Circle()
                    .stroke(.quaternary, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: isRevealed ? Double(comparison.score) / 100 : 0)
                    .stroke(scoreTint(comparison.score).gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(comparison.score)")
                        .font(.largeTitle.weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(comparison.score)))
                    Text("alike")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 120, height: 120)
            account(comparison.second, tint: .blue)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) {
            Text(comparison.verdict)
                .font(.headline)
                .offset(y: 28)
        }
        .padding(.bottom, 28)
        .accessibilityElement(children: .combine)
    }

    private func account(_ intel: ProfileIntel, tint: Color) -> some View {
        VStack(spacing: 6) {
            Text(intel.username.prefix(1).uppercased())
                .font(.title)
                .bold()
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(tint.gradient, in: .circle)
            Text("u/\(intel.username)")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            Text("\(intel.total) posts · \(intel.estimatedUTCOffset.map(IntelFormat.offset) ?? "?")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func measures(_ comparison: ProfileComparison) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            measure("Shared communities", comparison.communityOverlap, "Of all the subreddits either has posted in, how many both have.")
            measure("Hour-of-day rhythm", comparison.rhythmSimilarity, "How closely their posting lines up across the day.")
            measure("Day-of-week rhythm", comparison.weekdaySimilarity, "How closely their posting lines up across the week.")
            measure("Shared vocabulary", comparison.vocabularyOverlap, "Words both use often in titles.")
            measure("Post on the same days", comparison.sameDayShare, "How often the quieter account’s active days are also active for the other.")
            HStack {
                Text("Time zones")
                Spacer()
                switch comparison.timeZonesMatch {
                case true?: Label("Match", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case false?: Label("Differ", systemImage: "xmark.circle.fill").foregroundStyle(.secondary)
                case nil: Text("Not enough posts").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
        }
    }

    private func measure(_ title: LocalizedStringKey, _ value: Double, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(IntelFormat.percent(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            IntelMeter(value: value, tint: value > 0.6 ? .red : value > 0.3 ? .orange : .teal)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func notes(_ comparison: ProfileComparison) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let handoff = comparison.handoff {
                Label {
                    Text("u/\(handoff.earlier) stopped posting \(IntelFormat.day(handoff.lastPost)); u/\(handoff.later) started \(handoff.days) days later, on \(IntelFormat.day(handoff.firstPost)).")
                } icon: {
                    Image(systemName: "arrow.triangle.swap")
                        .foregroundStyle(.orange)
                }
            } else if comparison.sameDayShare < 0.1, min(comparison.first.activeDays, comparison.second.activeDays) >= 20 {
                Label("Both were active over the same period but almost never on the same day, which can happen when one person switches between accounts.", systemImage: "arrow.left.arrow.right")
            }
            Label("Similar behavior isn’t proof that two accounts belong to the same person. Use this alongside other evidence.", systemImage: "info.circle")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private func compare() {
        guard let profile = session.profile, let other = others.first(where: { $0.username == otherUsername }) else {
            comparison = nil
            return
        }
        isRevealed = false
        comparison = ProfileComparison(first: profile, second: other)
        withAnimation(.spring(duration: 1.1, bounce: 0.2).delay(0.2)) {
            isRevealed = true
        }
    }

    private func scoreTint(_ score: Int) -> Color {
        switch score {
        case ..<35: .teal
        case ..<60: .orange
        default: .red
        }
    }

    private func close() {
        dismiss()
    }
}
