import Charts
import SwiftUI

/// Horizontal bars, largest first, with each name written above its bar and the count after it.
/// Names go in annotations rather than an axis, so long names never squeeze the bars.
struct RankedBarChart: View {
    let items: [(name: String, count: Int)]
    let tint: Color
    /// Off for images rendered offscreen, where there's no appearance to animate from.
    var animatesIn = true

    @State private var isRevealed = false
    @State private var hoveredIndex: Int?

    var body: some View {
        // Each item gets one unit of height: its bar in the lower half and its name above.
        // Explicit start and end values keep the bars horizontal even though both axes are numbers.
        Chart(items.indices, id: \.self) { index in
            let item = items[index]
            // Rows count up from the bottom, so the top rank gets the highest row.
            let row = Double(items.count - 1 - index)
            RectangleMark(
                xStart: .value("Start", 0),
                xEnd: .value("Count", !animatesIn || isRevealed ? item.count : 0),
                yStart: .value("Rank", row + 0.1),
                yEnd: .value("Rank", row + 0.45)
            )
            .foregroundStyle(tint.gradient)
            .opacity(hoveredIndex == nil || hoveredIndex == index ? 1 : 0.45)
            .clipShape(.capsule)
            .annotation(position: .top, alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize()
            }
            .annotation(position: .trailing, alignment: .leading) {
                Text(item.count, format: .number)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(item.name)
            .accessibilityValue("\(item.count)")
        }
        .chartYScale(domain: 0...Double(max(items.count, 1)))
        .chartXScale(domain: 0...Double(maxCount) * 1.08)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: Double(max(items.count, 1)) * Theme.chartRowHeight)
        .chartOverlay { proxy in
            // Highlights the row under the pointer.
            Rectangle()
                .fill(.clear)
                .contentShape(.rect)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        if let row: Double = proxy.value(atY: location.y) {
                            let index = items.count - 1 - Int(row)
                            hoveredIndex = items.indices.contains(index) ? index : nil
                        }
                    case .ended:
                        hoveredIndex = nil
                    }
                }
        }
        .animation(.snappy(duration: 0.2), value: hoveredIndex)
        .onAppear {
            guard animatesIn else { return }
            withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.25)) {
                isRevealed = true
            }
        }
    }

    /// Leaves room after the longest bar for its count.
    private var maxCount: Int {
        max(items.map(\.count).max() ?? 1, 1)
    }
}
