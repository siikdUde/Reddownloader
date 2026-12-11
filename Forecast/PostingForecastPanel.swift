import Charts
import SwiftUI

/// When the open user is likely to post next: the chance over the coming day and week, the
/// likeliest windows, their weekly rhythm, and whether their current silence is unusual.
struct PostingForecastPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var forecast: PostingForecast?
    @State private var includesComments = true
    @State private var savedCalendar: URL?

    private static let weekdaySymbols = Calendar.current.shortWeekdaySymbols

    var body: some View {
        Group {
            if let forecast, forecast.sampleSize >= 2 {
                content(forecast)
            } else if forecast != nil {
                ContentUnavailableView("Not Enough History", systemImage: "chart.line.uptrend.xyaxis", description: Text("A forecast needs at least two dated posts."))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Toggle("Include Comments", systemImage: "text.bubble", isOn: $includesComments)
                Button("Save Calendar", systemImage: "calendar.badge.plus", action: saveCalendar)
                    .disabled(forecast?.windows.isEmpty ?? true)
            }
        }
        .task(id: includesComments) {
            await build()
        }
    }

    private func content(_ forecast: PostingForecast) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                HStack {
                    Label(forecast.confidence.title, systemImage: "gauge.with.dots.needle.33percent")
                        .foregroundStyle(forecast.confidence.tint)
                    Text("Based on \(forecast.sampleSize) dated posts, with recent ones counting more. Times are in \(TimeZone.current.localizedName(for: .shortGeneric, locale: .current) ?? TimeZone.current.identifier).")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)

                MetricGrid {
                    MetricTile(title: "Next 24 Hours", value: forecast.chanceNext24Hours.formatted(.percent.precision(.fractionLength(0))), detail: String(localized: "Chance of at least one post"), systemImage: "clock.badge.checkmark", tint: .green)
                    MetricTile(title: "Next 7 Days", value: forecast.expectedNextWeek.formatted(.number.precision(.fractionLength(1))), detail: String(localized: "Expected posts"), systemImage: "calendar", tint: .blue)
                    MetricTile(title: "Recent Pace", value: forecast.postsPerWeek.formatted(.number.precision(.fractionLength(1))), detail: String(localized: "Posts per week"), systemImage: "speedometer", tint: .orange)
                    if let lastPost = forecast.lastPost {
                        MetricTile(title: "Last Post", value: lastPost.formatted(.relative(presentation: .named)), detail: silenceDetail(forecast), systemImage: "hourglass", tint: silenceTint(forecast))
                    }
                }

                nextWeekCard(forecast)
                windowsCard(forecast)
                HStack(alignment: .top, spacing: Theme.cardSpacing) {
                    rhythmCard(forecast)
                    gapsCard(forecast)
                }

                if let savedCalendar {
                    Label("Saved \(savedCalendar.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
    }

    private func nextWeekCard(_ forecast: PostingForecast) -> some View {
        InsightCard(title: "The Coming Week, Hour by Hour", systemImage: "chart.bar.xaxis") {
            Chart(forecast.slots) { slot in
                BarMark(x: .value("Hour", slot.start, unit: .hour), y: .value("Chance", slot.probability))
                    .foregroundStyle(Color.accentColor.gradient)
            }
            .chartYAxis {
                AxisMarks(format: FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0)))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated).day())
                }
            }
            .frame(height: Theme.chartHeight)
        }
    }

    private func windowsCard(_ forecast: PostingForecast) -> some View {
        InsightCard(title: "Likeliest Windows", systemImage: "scope") {
            if forecast.windows.isEmpty {
                Text("No standout windows; activity is spread evenly or has stopped.")
                    .foregroundStyle(.secondary)
            }
            ForEach(forecast.windows) { window in
                HStack(spacing: 12) {
                    Image(systemName: "clock.fill")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading) {
                        Text(window.start, format: .dateTime.weekday(.wide).month().day())
                            .bold()
                        Text("\(window.start.formatted(date: .omitted, time: .shortened)) – \(window.end.formatted(date: .omitted, time: .shortened))")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Gauge(value: window.probability) {
                        EmptyView()
                    } currentValueLabel: {
                        Text(window.probability, format: .percent.precision(.fractionLength(0)))
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(.green)
                    .scaleEffect(0.8)
                }
            }
        }
    }

    private func rhythmCard(_ forecast: PostingForecast) -> some View {
        InsightCard(title: "Weekly Rhythm", systemImage: "square.grid.4x3.fill") {
            let cells = forecast.weekHourShare.enumerated().flatMap { day, hours in
                hours.enumerated().map { (day: day, hour: $0.offset, share: $0.element) }
            }
            Chart(cells.indices, id: \.self) { index in
                let cell = cells[index]
                RectangleMark(
                    x: .value("Hour", cell.hour),
                    y: .value("Day", Self.weekdaySymbols[cell.day])
                )
                .foregroundStyle(by: .value("Share", cell.share))
            }
            .chartForegroundStyleScale(range: Gradient(colors: [.accentColor.opacity(0.05), .accentColor]))
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23])
            }
            .chartYScale(domain: Self.weekdaySymbols)
            .frame(height: 200)
        }
    }

    private func gapsCard(_ forecast: PostingForecast) -> some View {
        InsightCard(title: "Time Between Posts", systemImage: "arrow.left.and.right") {
            Chart(forecast.gapBuckets) { bucket in
                BarMark(x: .value("Gap", bucket.label), y: .value("Count", bucket.count))
                    .foregroundStyle(Color.orange.gradient)
            }
            .frame(height: 160)
            if let median = forecast.medianGapHours {
                Text("Typically \(Self.duration(hours: median)) between posts.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func silenceDetail(_ forecast: PostingForecast) -> String? {
        guard let percentile = forecast.silencePercentile else { return nil }
        if percentile >= 0.95 { return String(localized: "Longer than 95% of past gaps") }
        if percentile >= 0.75 { return String(localized: "Quieter than usual") }
        return String(localized: "Within their normal rhythm")
    }

    private func silenceTint(_ forecast: PostingForecast) -> Color {
        guard let percentile = forecast.silencePercentile else { return .secondary }
        return percentile >= 0.95 ? .red : percentile >= 0.75 ? .orange : .green
    }

    private static func duration(hours: Double) -> String {
        let interval = hours * 3600
        return Duration.seconds(interval).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 2))
    }

    private func build() async {
        guard let profile = session.profile else { return }
        let dates = profile.links.compactMap { link -> Date? in
            guard let post = link.redditPost, includesComments || post.kind == .post else { return nil }
            return post.created
        }
        let result = await Task.detached { PostingForecast.make(dates: dates) }.value
        withAnimation(Theme.animation) {
            forecast = result
        }
    }

    private func saveCalendar() {
        guard let forecast, let profile = session.profile, let folder = session.jobFolder else { return }
        let file = folder.appending(path: "Posting Forecast.ics")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try forecast.calendarFile(for: profile.username).write(to: file, atomically: true, encoding: .utf8)
            savedCalendar = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
