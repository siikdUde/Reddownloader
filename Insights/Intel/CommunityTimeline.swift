import Charts
import SwiftUI

/// When the user first and last posted in each of their main communities, as bars on a timeline,
/// in the order they joined. Hover or drag over a row to see its dates and post count.
struct CommunityTimeline: View {
    let communities: [ProfileIntel.CommunitySpan]

    @State private var selectedName: String?
    @State private var isRevealed = false

    private var selected: ProfileIntel.CommunitySpan? {
        communities.first { $0.name == selectedName }
    }

    var body: some View {
        Chart(communities) { community in
            // Single-day communities still get a visible sliver.
            let end = max(community.last, community.first.addingTimeInterval(3 * 86_400))
            BarMark(
                xStart: .value("Joined", community.first),
                xEnd: .value("Last post", isRevealed ? end : community.first.addingTimeInterval(86_400)),
                y: .value("Community", community.name)
            )
            .foregroundStyle(Theme.redditTint.gradient)
            .opacity(selectedName == nil || selectedName == community.name ? 1 : 0.35)
            .cornerRadius(4)
            .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                if isRevealed {
                    Text(community.count, format: .number)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel("r/\(community.name)")
            .accessibilityValue("\(community.count) posts, from \(IntelFormat.day(community.first)) to \(IntelFormat.day(community.last))")
        }
        .chartYSelection(value: $selectedName)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisValueLabel {
                    if let name = value.as(String.self) {
                        Text("r/\(name)")
                            .font(.caption)
                            .bold(name == selectedName)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .frame(height: max(Double(communities.count) * 28, 120))
        .overlay(alignment: .topTrailing) {
            if let selected {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("r/\(selected.name)")
                        .font(.caption)
                        .bold()
                    Text("\(IntelFormat.day(selected.first)) – \(IntelFormat.day(selected.last))")
                        .font(.caption)
                    Text("\(selected.count) posts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
                .glassEffect(.regular, in: .rect(cornerRadius: 10))
                .transition(.scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.snappy, value: selectedName)
        .onAppear {
            withAnimation(.spring(duration: 1.2, bounce: 0.15).delay(0.2)) {
                isRevealed = true
            }
        }
    }
}
