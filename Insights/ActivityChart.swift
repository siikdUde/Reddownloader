import Charts
import SwiftUI

/// Posts per month, stacked by whether they're still visible, hidden, removed, or deleted.
/// Bars rise when the chart appears; hover or drag across it to read any month's total.
struct ActivityChart: View {
    let stats: ProfileStats
    /// Off for images rendered offscreen, where there's no appearance to animate from.
    var animatesIn = true

    @State private var isRevealed = false
    @State private var selectedMonth: Date?

    private var showsValues: Bool {
        !animatesIn || isRevealed
    }

    /// The selected month's start and total, across all kinds of post.
    private var selection: (month: Date, total: Int)? {
        guard let selectedMonth,
              let month = Calendar.current.dateInterval(of: .month, for: selectedMonth)?.start else { return nil }
        let total = stats.monthly.filter { $0.month == month }.reduce(0) { $0 + $1.count }
        return total > 0 ? (month, total) : nil
    }

    var body: some View {
        Chart {
            ForEach(stats.monthly) { item in
                BarMark(
                    x: .value("Month", item.month, unit: .month),
                    y: .value("Posts", showsValues ? item.count : 0)
                )
                .foregroundStyle(by: .value("Kind", item.category))
                .opacity(selection == nil || selection?.month == item.month ? 1 : 0.4)
            }

            if let selection {
                RuleMark(x: .value("Month", selection.month, unit: .month))
                    .foregroundStyle(.secondary.opacity(0.3))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(selection.month, format: .dateTime.month(.abbreviated).year())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(selection.total) posts")
                                .font(.caption)
                                .bold()
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassEffect(.regular, in: .rect(cornerRadius: 8))
                    }
            }
        }
        .chartForegroundStyleScale(domain: VisibilityPalette.names, range: VisibilityPalette.colors)
        .chartLegend(position: .bottom, alignment: .leading)
        .chartXSelection(value: $selectedMonth)
        .frame(height: Theme.chartHeight)
        .animation(.snappy(duration: 0.2), value: selectedMonth)
        .onAppear {
            guard animatesIn else { return }
            withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.2)) {
                isRevealed = true
            }
        }
        .accessibilityLabel("Posts per month")
    }
}
