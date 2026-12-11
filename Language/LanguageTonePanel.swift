import Charts
import SwiftUI

/// The mood, languages, emoji, and writing habits of the user's titles, worked out on device.
struct LanguageTonePanel: View {
    @Environment(DownloadSession.self) private var session
    @State private var analysis: TitleLanguageAnalysis?
    @State private var selectedMonth: Date?

    var body: some View {
        Group {
            if let analysis {
                ScrollView {
                    content(analysis)
                        .padding()
                }
            } else {
                ProgressView("Reading titles…")
            }
        }
        .task {
            guard let profile = session.profile else { return }
            let result = await TitleLanguageAnalysis.analyze(profile)
            withAnimation(Theme.animation) {
                analysis = result
            }
        }
    }

    private func content(_ analysis: TitleLanguageAnalysis) -> some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                IntelTile(title: "Overall Mood", value: analysis.averageMood.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())),
                          detail: String(localized: analysis.moodDescription), systemImage: "face.smiling", tint: analysis.averageMood >= 0 ? .green : .red,
                          explanation: "Apple’s on-device sentiment model scores each title from −1 (negative) to +1 (positive). This is the average across \(analysis.titleCount) titles.",
                          meter: (analysis.averageMood + 1) / 2)
                IntelTile(title: "Words per Title", value: analysis.averageWords.formatted(.number.precision(.fractionLength(1))), systemImage: "textformat.abc", tint: .cyan,
                          explanation: "The average number of words in a title.")
                IntelTile(title: "Questions", value: IntelFormat.percent(analysis.questionShare), systemImage: "questionmark.bubble.fill", tint: .blue,
                          explanation: "Titles that ask something, a sign of discussion rather than sharing.", meter: analysis.questionShare)
                IntelTile(title: "Exclamations", value: IntelFormat.percent(analysis.exclamationShare), systemImage: "exclamationmark.bubble.fill", tint: .orange,
                          explanation: "Titles with an exclamation mark.", meter: analysis.exclamationShare)
                IntelTile(title: "Capitals", value: IntelFormat.percent(analysis.shoutingShare), systemImage: "textformat.size.larger", tint: .pink,
                          explanation: "Titles with at least one word written in capitals, like WOW.", meter: analysis.shoutingShare)
                IntelTile(title: "Emoji", value: IntelFormat.percent(analysis.emojiShare), systemImage: "face.smiling.inverse", tint: .yellow,
                          explanation: "Titles that include at least one emoji.", meter: analysis.emojiShare)
            }

            if analysis.moodByMonth.count > 1 {
                InsightCard(title: "Mood Over Time", systemImage: "waveform.path.ecg") {
                    moodChart(analysis)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.sourceCardWidth), spacing: Theme.cardSpacing, alignment: .top)], spacing: Theme.cardSpacing) {
                if !analysis.mostPositive.isEmpty {
                    InsightCard(title: "Most Positive", systemImage: "sun.max") {
                        titles(analysis.mostPositive, tint: .green)
                    }
                }
                if !analysis.mostNegative.isEmpty {
                    InsightCard(title: "Most Negative", systemImage: "cloud.rain") {
                        titles(analysis.mostNegative, tint: .red)
                    }
                }
                if !analysis.languages.isEmpty {
                    InsightCard(title: "Languages", systemImage: "globe") {
                        RankedBarChart(items: analysis.languages.map { (name: $0.name, count: $0.count) }, tint: .indigo)
                    }
                }
                if !analysis.emoji.isEmpty {
                    InsightCard(title: "Favorite Emoji", systemImage: "face.smiling") {
                        FlowLayout(spacing: 8) {
                            ForEach(analysis.emoji) { emoji in
                                HStack(spacing: 4) {
                                    Text(emoji.name)
                                        .font(.title2)
                                    Text(emoji.count, format: .number)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.quaternary, in: .capsule)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }

            Label("Sentiment and language come from Apple’s Natural Language framework, on this device. Scores are rough, and sarcasm or slang can fool them.", systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func moodChart(_ analysis: TitleLanguageAnalysis) -> some View {
        let selected = selectedMonth.flatMap { date in
            analysis.moodByMonth.min { abs($0.month.timeIntervalSince(date)) < abs($1.month.timeIntervalSince(date)) }
        }

        return Chart {
            RuleMark(y: .value("Neutral", 0))
                .foregroundStyle(.secondary.opacity(0.4))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            ForEach(analysis.moodByMonth) { month in
                BarMark(x: .value("Month", month.month, unit: .month), y: .value("Mood", month.average))
                    .foregroundStyle(month.average >= 0 ? Color.green.gradient : Color.red.gradient)
                    .opacity(selected == nil || selected?.id == month.id ? 1 : 0.4)
            }
            if let selected {
                RuleMark(x: .value("Month", selected.month, unit: .month))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(spacing: 0) {
                            Text(IntelFormat.month(selected.month))
                                .font(.caption)
                            Text("\(selected.average.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always()))) · \(selected.count) titles")
                                .font(.caption)
                                .bold()
                        }
                        .padding(6)
                        .glassEffect(.regular, in: .rect(cornerRadius: 8))
                    }
            }
        }
        .chartYScale(domain: -1...1)
        .chartXSelection(value: $selectedMonth)
        .frame(height: Theme.chartHeight)
        .animation(.snappy(duration: 0.2), value: selectedMonth)
    }

    private func titles(_ titles: [TitleLanguageAnalysis.ScoredTitle], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(titles) { title in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title.title)
                            .lineLimit(2)
                        Text("r/\(title.subreddit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(title.score.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
