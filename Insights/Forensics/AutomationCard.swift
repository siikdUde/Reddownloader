import SwiftUI

/// How bot-like or spam-like the posting looks: an overall score, the signals behind it, and any
/// titles posted again and again.
struct AutomationCard: View {
    let signals: AutomationSignals
    let repeatedTitles: [ProfileForensics.RepeatedTitle]

    @State private var isRevealed = false

    private var tint: Color {
        switch signals.score {
        case ..<25: .green
        case ..<50: .orange
        default: .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Gauge(value: isRevealed ? Double(signals.score) : 0, in: 0...100) {
                    EmptyView()
                } currentValueLabel: {
                    Text(signals.isInconclusive ? "–" : "\(signals.score)")
                        .monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(tint)
                .scaleEffect(1.3)
                .frame(width: 70, height: 70)

                VStack(alignment: .leading, spacing: 2) {
                    Text(signals.verdict)
                        .font(.headline)
                    Text("Hints only. Some people really are this regular.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            signal("Evenly spaced posts", value: signals.regularity, detail: "Scheduled posting leaves nearly identical gaps.")
            signal("Rapid-fire posts", value: signals.rapidFire, detail: "Posts within two minutes of the previous one.")
            signal(
                "Same minute each hour",
                value: signals.minuteClustering,
                detail: signals.favoriteMinute.map { String(localized: "Often posts at :\(FolderNaming.zeroPadded($0, width: 2)).") } ?? String(localized: "Posts are spread across the hour.")
            )
            signal("Reused titles", value: min(signals.repostShare * 2, 1), detail: String(localized: "\(IntelFormat.percent(signals.repostShare)) of titles were used more than once."))

            if !repeatedTitles.isEmpty {
                DisclosureGroup("Titles posted more than once (\(repeatedTitles.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(repeatedTitles) { title in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(title.title)
                                        .lineLimit(2)
                                    Spacer()
                                    Text("×\(title.count)")
                                        .font(.callout)
                                        .bold()
                                        .monospacedDigit()
                                }
                                Text(title.subreddits.map { "r/\($0)" }.formatted(.list(type: .and)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
        .onAppear {
            withAnimation(.spring(duration: 1, bounce: 0.2).delay(0.2)) {
                isRevealed = true
            }
        }
    }

    private func signal(_ title: LocalizedStringKey, value: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.callout)
                Spacer()
                Text(IntelFormat.percent(value))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            IntelMeter(value: value, tint: value > 0.5 ? .red : value > 0.25 ? .orange : .green)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
