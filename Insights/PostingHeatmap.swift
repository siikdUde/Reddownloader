import Charts
import SwiftUI

/// When the user tends to post: a grid of weekdays by hour, darker where there are more posts.
///
/// Both axes are numeric, with each cell spanning one hour and one day, so labels can sit exactly
/// at the centers of their rows.
struct PostingHeatmap: View {
    let stats: ProfileStats

    /// The gap around each cell, as a fraction of an hour or a day.
    private let inset = 0.08

    var body: some View {
        Chart(stats.heatmap) { cell in
            // Sunday is the top row, so rows count down from 7.
            let row = Double(7 - cell.weekday)
            RectangleMark(
                xStart: .value("Hour", Double(cell.hour) + inset),
                xEnd: .value("Hour", Double(cell.hour + 1) - inset),
                yStart: .value("Day", row + inset),
                yEnd: .value("Day", row + 1 - inset)
            )
            .foregroundStyle(by: .value("Posts", cell.count))
            .cornerRadius(3)
            .accessibilityLabel("\(weekdayName(cell.weekday)), \(hourLabel(cell.hour))")
            .accessibilityValue("\(cell.count) posts")
        }
        .chartForegroundStyleScale(range: Gradient(colors: [Theme.redditTint.opacity(0.2), Theme.redditTint]))
        .chartXScale(domain: 0...24)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let hour = value.as(Double.self) {
                        Text(hourLabel(Int(hour)))
                    }
                }
            }
        }
        .chartYScale(domain: 0...7)
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: 0.5, to: 7, by: 1))) { value in
                AxisValueLabel {
                    if let center = value.as(Double.self) {
                        Text(weekdayName(7 - Int(center)))
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .frame(height: Theme.chartHeight)
    }

    /// `weekday` counts from 1 (Sunday), as `Calendar` does.
    private func weekdayName(_ weekday: Int) -> String {
        let names = Calendar.current.shortWeekdaySymbols
        return names[(weekday - 1 + names.count) % names.count]
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(hour: hour % 24)) ?? .now
        return date.formatted(.dateTime.hour())
    }
}
