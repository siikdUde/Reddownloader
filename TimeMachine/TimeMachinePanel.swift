import Charts
import SwiftUI

/// Replays the account month by month: scrub or press Play to watch posts appear, with the
/// running total, the communities active that month, and that month's posts.
struct TimeMachinePanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var months: [TimeMachineMonth] = []
    @State private var position = 0.0
    @State private var isPlaying = false

    private var current: TimeMachineMonth? {
        months.isEmpty ? nil : months[min(Int(position.rounded()), months.count - 1)]
    }

    var body: some View {
        Group {
            if let current {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    header(current)
                    runningTotal(current)
                    if !current.communities.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(current.communities, id: \.name) { community in
                                Text("r/\(community.name) · \(community.count)")
                                    .font(.callout)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Theme.redditTint.opacity(0.15), in: .capsule)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .animation(.spring(duration: 0.4, bounce: 0.3), value: current.id)
                    }
                    posts(current)
                }
                .padding()
            } else {
                ContentUnavailableView("No Dated Posts", systemImage: "clock", description: Text("This profile has no posts with dates to replay."))
            }
        }
        .task {
            guard let profile = session.profile else { return }
            months = TimeMachineMonth.months(in: profile)
        }
        .task(id: isPlaying) {
            while isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.1))
                guard isPlaying else { break }
                if Int(position.rounded()) >= months.count - 1 {
                    isPlaying = false
                } else {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) {
                        position = Double(Int(position.rounded()) + 1)
                    }
                }
            }
        }
    }

    private func header(_ month: TimeMachineMonth) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                if !isPlaying, Int(position.rounded()) >= months.count - 1 {
                    position = 0
                }
                isPlaying.toggle()
            }
            .labelStyle(.iconOnly)
            .font(.largeTitle)
            .buttonStyle(.borderless)
            .contentTransition(.symbolEffect(.replace))
            .keyboardShortcut(.space, modifiers: [])

            VStack(alignment: .leading, spacing: 2) {
                Text(IntelFormat.month(month.start))
                    .font(.largeTitle)
                    .bold()
                    .contentTransition(.numericText())
                Text("\(month.links.count) posts this month · \(month.cumulative) so far")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .animation(.smooth, value: month.id)

            Spacer()
        }
    }

    private func runningTotal(_ month: TimeMachineMonth) -> some View {
        VStack(spacing: 6) {
            Chart(months) { item in
                AreaMark(x: .value("Month", item.start, unit: .month), y: .value("Total", item.cumulative))
                    .foregroundStyle(LinearGradient(colors: [Theme.redditTint.opacity(0.35), Theme.redditTint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Month", item.start, unit: .month), y: .value("Total", item.cumulative))
                    .foregroundStyle(Theme.redditTint)
                RuleMark(x: .value("Now", month.start, unit: .month))
                    .foregroundStyle(.primary.opacity(0.5))
            }
            .chartYAxis(.hidden)
            .frame(height: 90)

            Slider(value: $position, in: 0...Double(max(months.count - 1, 1)), step: 1) {
                Text("Month")
            }
            .disabled(months.count < 2)
            .accessibilityValue(IntelFormat.month(month.start))
        }
    }

    private func posts(_ month: TimeMachineMonth) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                ForEach(month.links) { link in
                    VStack(alignment: .leading, spacing: 4) {
                        PostThumbnail(link: link)
                        Text(link.displayTitle)
                            .font(.caption)
                            .lineLimit(2)
                    }
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                    .onTapGesture {
                        session.inspectedLinkID = link.id
                        session.activePanel = nil
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: Text("Inspect")) {
                        session.inspectedLinkID = link.id
                        session.activePanel = nil
                    }
                }
            }
            .id(month.id)
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: month.id)
    }
}
