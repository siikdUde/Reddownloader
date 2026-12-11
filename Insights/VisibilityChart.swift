import Charts
import SwiftUI

/// A donut showing how much of the profile is still visible and how much is gone.
struct VisibilityChart: View {
    let stats: ProfileStats

    var body: some View {
        Chart(stats.visibility) { item in
            SectorMark(
                angle: .value("Posts", item.count),
                innerRadius: .ratio(0.6),
                angularInset: 1.5
            )
            .cornerRadius(4)
            .foregroundStyle(by: .value("Kind", item.name))
        }
        .chartForegroundStyleScale(domain: VisibilityPalette.names, range: VisibilityPalette.colors)
        .chartLegend(position: .trailing, alignment: .center)
        .chartBackground { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let rect = geometry[frame]
                    VStack(spacing: 0) {
                        Text(goneShare, format: .percent.precision(.fractionLength(0)))
                            .font(.title2)
                            .bold()
                        Text("gone")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .frame(height: Theme.chartHeight)
    }

    /// The share of posts that are hidden, removed, or deleted.
    private var goneShare: Double {
        let total = stats.visibility.reduce(0) { $0 + $1.count }
        guard total > 0 else { return 0 }
        let visible = String(localized: PostVisibility.visible.title)
        let comment = String(localized: "Comment")
        let gone = stats.visibility.filter { $0.name != visible && $0.name != comment }.reduce(0) { $0 + $1.count }
        return Double(gone) / Double(total)
    }
}
