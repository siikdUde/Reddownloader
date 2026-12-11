import SwiftUI

/// A year of posting at a glance: one square per day, darker on busier days, a column per week.
/// Pick a year, then hover or drag over the squares to read any day.
struct ActivityCalendar: View {
    let dailyCounts: [Date: Int]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The year shown, or `nil` for the newest year with posts.
    @State private var year: Int?
    @State private var layout: CalendarYearLayout?
    @State private var hoveredDay: Date?
    @State private var isRevealed = false

    private static let spacing = 3.0

    var body: some View {
        let layout = layout ?? CalendarYearLayout(dailyCounts: [:])
        let weeks = layout.weeks

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Group {
                    if let hoveredDay {
                        Text("\(dailyCounts[hoveredDay] ?? 0) posts on \(Self.dayName(hoveredDay))")
                    } else {
                        Text("\(layout.total) posts in \(String(layout.year))")
                    }
                }
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .contentTransition(.numericText())

                Spacer()

                if layout.years.count > 1 {
                    Picker("Year", selection: $year) {
                        ForEach(layout.years, id: \.self) { year in
                            Text(String(year)).tag(Int?.some(year))
                        }
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                    .labelsHidden()
                }
            }

            // Every column is equally flexible, so the squares share the width and stay square.
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(weeks.indices, id: \.self) { column in
                    VStack(spacing: Self.spacing) {
                        ForEach(0..<7, id: \.self) { row in
                            square(for: weeks[column][row], column: column, maxCount: layout.maxCount)
                        }
                    }
                }
            }

            legend
        }
        .animation(.snappy(duration: 0.15), value: hoveredDay)
        .animation(Theme.animation, value: layout.year)
        .task(id: year) {
            let layout = CalendarYearLayout(dailyCounts: dailyCounts, year: year)
            self.layout = layout
            // Gives the year picker a selection matching what's shown.
            if year == nil {
                year = layout.year
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .easeOut(duration: 0.8)) {
                isRevealed = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posting calendar")
        .accessibilityValue("\(layout.total) posts in \(String(layout.year))")
    }

    @ViewBuilder
    private func square(for day: Date?, column: Int, maxCount: Int) -> some View {
        if let day {
            let count = dailyCounts[day] ?? 0
            RoundedRectangle(cornerRadius: 2.5)
                .fill(color(for: count, maxCount: maxCount))
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    if hoveredDay == day {
                        RoundedRectangle(cornerRadius: 2.5)
                            .strokeBorder(.primary, lineWidth: 1.5)
                    }
                }
                .scaleEffect(hoveredDay == day ? 1.5 : 1)
                .zIndex(hoveredDay == day ? 1 : 0)
                .opacity(isRevealed ? 1 : 0)
                // Weeks fade in from left to right.
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(Double(column) * 0.012), value: isRevealed)
                .onContinuousHover { phase in
                    switch phase {
                    case .active: hoveredDay = day
                    case .ended: if hoveredDay == day { hoveredDay = nil }
                    }
                }
        } else {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
        }
    }

    private var legend: some View {
        HStack(spacing: 4) {
            Text("Less")
            ForEach([0, 1, 2, 3, 4], id: \.self) { level in
                RoundedRectangle(cornerRadius: 2)
                    .fill(color(forLevel: level))
                    .frame(width: 10, height: 10)
            }
            Text("More")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Days are UTC, so they're named in UTC too, or they'd shift a day for many time zones.
    private static func dayName(_ day: Date) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.wide).month().day()
        style.timeZone = .gmt
        return day.formatted(style)
    }

    private func color(for count: Int, maxCount: Int) -> Color {
        guard count > 0 else { return color(forLevel: 0) }
        let fraction = Double(count) / Double(maxCount)
        return color(forLevel: fraction > 0.66 ? 4 : fraction > 0.33 ? 3 : fraction > 0.1 ? 2 : 1)
    }

    private func color(forLevel level: Int) -> Color {
        level == 0 ? Color.secondary.opacity(0.12) : Theme.redditTint.opacity(0.25 * Double(level))
    }
}

#Preview {
    ActivityCalendar(dailyCounts: ProfileIntel(profile: .sample).dailyCounts)
        .padding()
        .frame(width: 720)
}
