import Charts
import SwiftUI

/// Tests whether the open user's activity changed around real-world events you list: how much
/// they posted before and after, how unusual that is for them, and which communities they turned
/// to afterward.
struct EventCorrelationPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var events: [ResearchEvent] = ResearchCache.load([ResearchEvent].self, from: "events.json") ?? []
    @State private var newDate = Date.now
    @State private var newLabel = ""
    @State private var pasted = ""
    @State private var windowDays = 7
    @State private var includesComments = true
    @State private var correlation: EventCorrelation?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                eventsCard
                if let correlation {
                    chartCard(correlation)
                    resultsCard(correlation)
                }
            }
            .padding()
        }
        .task(id: Key(events: events, window: windowDays, comments: includesComments)) {
            ResearchCache.save(events, to: "events.json")
            correlation = await compute()
        }
    }

    private struct Key: Hashable {
        let events: [ResearchEvent]
        let window: Int
        let comments: Bool
    }

    private var eventsCard: some View {
        InsightCard(title: "Events", systemImage: "calendar.badge.clock") {
            Text("Add dates that matter to your research. Events are shared across accounts.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                DatePicker("Date", selection: $newDate, displayedComponents: .date)
                    .labelsHidden()
                TextField("What happened", text: $newLabel)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addEvent)
                Button("Add", systemImage: "plus", action: addEvent)
                    .disabled(newLabel.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            DisclosureGroup("Paste many (one per line: 2024-11-05, label)") {
                TextEditor(text: $pasted)
                    .font(.callout.monospaced())
                    .frame(height: 80)
                Button("Add Pasted Events") {
                    events += EventCorrelation.parse(pasted)
                    pasted = ""
                }
                .disabled(EventCorrelation.parse(pasted).isEmpty)
            }
            ForEach(events.sorted { $0.date < $1.date }) { event in
                HStack {
                    Text(event.date, format: .dateTime.year().month().day())
                        .monospacedDigit()
                        .frame(width: 110, alignment: .leading)
                    Text(event.label)
                    Spacer()
                    Button("Remove", systemImage: "minus.circle") {
                        events.removeAll { $0.id == event.id }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                Picker("Compare", selection: $windowDays) {
                    Text("3 days").tag(3)
                    Text("7 days").tag(7)
                    Text("14 days").tag(14)
                    Text("30 days").tag(30)
                }
                .fixedSize()
                Text("before and after each event")
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("Include archived comments", isOn: $includesComments)
                    .fixedSize()
            }
        }
    }

    private func chartCard(_ correlation: EventCorrelation) -> some View {
        InsightCard(title: "Daily Activity", systemImage: "chart.xyaxis.line") {
            Chart {
                ForEach(correlation.days) { day in
                    BarMark(x: .value("Day", day.date, unit: .day), y: .value("Posts", day.count))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                }
                ForEach(correlation.results) { result in
                    RuleMark(x: .value("Event", result.event.date))
                        .foregroundStyle(result.isNotable ? Color.red : Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                        .annotation(position: .top, alignment: .leading) {
                            Text(result.event.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                }
                RuleMark(y: .value("Usual", correlation.baseline))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            .frame(height: 220)
            Text("On a usual day this account posts \(correlation.baseline.formatted(.number.precision(.fractionLength(2)))) times (± \(correlation.deviation.formatted(.number.precision(.fractionLength(2))))).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func resultsCard(_ correlation: EventCorrelation) -> some View {
        InsightCard(title: "Around Each Event", systemImage: "arrow.left.and.right") {
            if correlation.results.isEmpty {
                Text("Add an event to compare.")
                    .foregroundStyle(.secondary)
            }
            ForEach(correlation.results) { result in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(result.event.label)
                            .bold()
                        Text(result.event.date, format: .dateTime.year().month().day())
                            .foregroundStyle(.secondary)
                        Spacer()
                        if result.isNotable {
                            Label(result.zScore > 0 ? "Unusually active" : "Unusually quiet", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .font(.callout.bold())
                        }
                    }
                    Text("\(result.before.formatted(.number.precision(.fractionLength(2)))) a day before → \(result.after.formatted(.number.precision(.fractionLength(2)))) after · \(result.zScore.formatted(.number.precision(.fractionLength(1)))) σ from usual")
                        .font(.callout.monospacedDigit())
                    if !result.newCommunities.isEmpty {
                        Text("Started posting in: \(result.newCommunities.prefix(8).map { "r/\($0)" }.joined(separator: ", "))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
            }
            Text("σ counts how far the after-window is from this account’s usual daily level. Beyond ±2 is unusual, but a single event can’t show cause.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func addEvent() {
        let label = newLabel.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return }
        events.append(ResearchEvent(date: newDate, label: label))
        newLabel = ""
    }

    private func compute() async -> EventCorrelation? {
        guard let profile = session.profile else { return nil }
        var activity: [(date: Date, subreddit: String)] = profile.links.compactMap { link in
            guard let post = link.redditPost, let created = post.created else { return nil }
            return (created, post.subreddit)
        }
        if includesComments {
            struct Cached: Codable { let comments: [ArchivedComment] }
            let comments = ResearchCache.load(Cached.self, from: "comments-\(profile.username.lowercased()).json")?.comments ?? []
            activity += comments.map { ($0.created, $0.subreddit) }
        }
        let events = events
        let window = windowDays
        let items = activity
        return await Task.detached { EventCorrelation.run(activity: items, events: events, windowDays: window) }.value
    }
}
