import SwiftUI

/// The profile's headline numbers: how much, since when, how often, and when they're most active.
struct KeyNumbersRow: View {
    let stats: ProfileStats

    var body: some View {
        FlowLayout(spacing: 8) {
            StatChip(title: "media posts", value: stats.totalPosts, systemImage: "photo.stack")
            if let firstPost = stats.firstPost {
                FactChip(systemImage: "calendar", text: Text("since \(firstPost, format: .dateTime.month(.abbreviated).year())"))
            }
            FactChip(
                systemImage: "speedometer",
                text: Text("\(stats.postsPerMonth, format: .number.precision(.fractionLength(1))) a month")
            )
            if let busiest = stats.busiestMonth {
                FactChip(systemImage: "flame", text: Text("busiest \(busiest.month, format: .dateTime.month(.abbreviated).year())"))
            }
            if let peak = stats.peakHour {
                FactChip(systemImage: "clock", text: Text("usually \(peakDescription(peak))"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func peakDescription(_ peak: ProfileStats.HourCount) -> String {
        let calendar = Calendar.current
        let day = calendar.weekdaySymbols[(peak.weekday - 1) % 7]
        let time = calendar.date(from: DateComponents(hour: peak.hour))?.formatted(.dateTime.hour()) ?? ""
        return String(localized: "\(day)s around \(time)")
    }
}
