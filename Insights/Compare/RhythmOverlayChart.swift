import Charts
import SwiftUI

/// Both accounts' posting across the day, as a share of each one's posts, drawn on top of each
/// other so matching habits line up. Hover or drag to compare any hour.
struct RhythmOverlayChart: View {
    let comparison: ProfileComparison

    @State private var selectedHour: Int?

    private struct Point: Identifiable {
        let user: String
        let hour: Int
        let share: Double
        var id: String { "\(user)-\(hour)" }
    }

    private var points: [Point] {
        [comparison.first, comparison.second].flatMap { intel in
            let total = max(intel.hourlyUTC.reduce(0, +), 1)
            return intel.hourlyUTC.enumerated().map { Point(user: "u/\(intel.username)", hour: $0.offset, share: Double($0.element) / Double(total)) }
        }
    }

    var body: some View {
        let points = points

        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Hour (UTC)", point.hour), y: .value("Share", point.share), stacking: .unstacked)
                    .foregroundStyle(by: .value("User", point.user))
                    .opacity(0.18)
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Hour (UTC)", point.hour), y: .value("Share", point.share))
                    .foregroundStyle(by: .value("User", point.user))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            if let selectedHour {
                RuleMark(x: .value("Hour (UTC)", selectedHour))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(IntelFormat.hour(selectedHour)) UTC")
                                .font(.caption)
                                .bold()
                            ForEach(points.filter { $0.hour == selectedHour }) { point in
                                Text("\(point.user): \(IntelFormat.percent(point.share))")
                                    .font(.caption)
                                    .monospacedDigit()
                            }
                        }
                        .padding(8)
                        .glassEffect(.regular, in: .rect(cornerRadius: 10))
                    }
            }
        }
        .chartForegroundStyleScale(range: [Theme.redditTint, Color.blue])
        .chartXScale(domain: 0...23)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hour = value.as(Int.self) {
                        Text(IntelFormat.hour(hour))
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartXSelection(value: $selectedHour)
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 190)
        .animation(.snappy(duration: 0.2), value: selectedHour)
        .accessibilityLabel("Posting by hour for both accounts")
    }
}
