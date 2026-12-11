import SwiftUI

/// The account's history as a vertical timeline of events that slide in one after another.
/// Community joins can be hidden when there are many.
struct EventTimeline: View {
    let events: [AccountEvent]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsJoins = true
    @State private var visibleCount = 0

    private var shown: [AccountEvent] {
        showsJoins ? events : events.filter { $0.kind != .joinedCommunity }
    }

    var body: some View {
        let shown = shown

        VStack(alignment: .leading, spacing: 12) {
            Toggle("Show new communities", isOn: $showsJoins.animation(Theme.animation))
                .toggleStyle(.switch)
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(shown.enumerated(), id: \.element.id) { index, event in
                    row(for: event, isLast: index == shown.count - 1)
                        .opacity(index < visibleCount ? 1 : 0)
                        .offset(x: index < visibleCount || reduceMotion ? 0 : -16)
                }
            }
        }
        .task {
            // Events appear in order, like the history playing out.
            for count in 1...max(events.count, 1) {
                withAnimation(.spring(duration: 0.4, bounce: 0.2)) {
                    visibleCount = count
                }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 45))
            }
        }
    }

    private func row(for event: AccountEvent, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: event.systemImage)
                    .font(.caption)
                    .bold()
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(event.tint.gradient, in: .circle)
                if !isLast {
                    Rectangle()
                        .fill(.quaternary)
                        .frame(width: 2)
                        .frame(minHeight: 18, maxHeight: .infinity)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.callout.weight(.semibold))
                if let detail = event.detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Group {
                    if let end = event.endDate {
                        Text("\(IntelFormat.day(event.date)) – \(IntelFormat.day(end))")
                    } else if event.kind == .takedownWave {
                        Text(IntelFormat.month(event.date))
                    } else {
                        Text(IntelFormat.day(event.date))
                    }
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            .padding(.bottom, isLast ? 0 : 14)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
