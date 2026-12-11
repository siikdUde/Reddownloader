import Charts
import SwiftUI

/// Charts how often terms are used in chosen communities over time, measured across the whole
/// archive including deleted content, with the accounts that use each term most.
struct RedditTrendsPanel: View {
    @Environment(DownloadSession.self) private var session

    private enum Range: Int, CaseIterable, Identifiable {
        case threeMonths = 90
        case year = 365
        case threeYears = 1_095
        case allTime = 7_300
        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .threeMonths: "3 months"
            case .year: "1 year"
            case .threeYears: "3 years"
            case .allTime: "Since 2006"
            }
        }

        var frequency: ArchiveAggregates.Frequency {
            switch self {
            case .threeMonths: .day
            case .year: .week
            case .threeYears, .allTime: .month
            }
        }

        var start: Date {
            self == .allTime ? Date(timeIntervalSince1970: 1_136_073_600) : Date.now.addingTimeInterval(-Double(rawValue) * 86_400)
        }
    }

    @State private var termsText = ""
    @State private var subredditsText = ""
    @State private var source = RedditTrends.Source.comments
    @State private var range = Range.year
    @State private var normalizes = true
    @State private var showsRate = false
    @State private var trends: RedditTrends?
    @State private var progress: String?
    @State private var task: Task<Void, Never>?
    @State private var log = ResearchLog()
    @State private var saved: URL?

    private var terms: [String] { list(termsText, limit: 5) }
    private var subreddits: [String] {
        list(subredditsText, limit: 5).map { name in
            var name = name
            for prefix in ["/r/", "r/"] where name.lowercased().hasPrefix(prefix) {
                name = String(name.dropFirst(prefix.count))
            }
            return name
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                form
                if let trends {
                    results(trends)
                }
                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(trends == nil)
            }
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var form: some View {
        InsightCard(title: "What to Measure", systemImage: "chart.line.uptrend.xyaxis") {
            TextField("Terms, separated by commas (up to 5)", text: $termsText)
                .textFieldStyle(.roundedBorder)
            TextField("Subreddits, separated by commas (up to 5)", text: $subredditsText)
                .textFieldStyle(.roundedBorder)
                .onSubmit(run)
            HStack {
                Picker("Search", selection: $source) {
                    ForEach(RedditTrends.Source.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                Picker("Period", selection: $range) {
                    ForEach(Range.allCases) { Text($0.title).tag($0) }
                }
                .fixedSize()
                Toggle("Compare with all activity", isOn: $normalizes)
                    .help("Also counts everything posted, so a term’s growth can be told apart from the community simply getting busier.")
            }
            HStack {
                if let progress {
                    ProgressView()
                        .controlSize(.small)
                    Text(progress)
                        .foregroundStyle(.secondary)
                    Button("Stop", systemImage: "stop.fill") { task?.cancel() }
                } else {
                    Button("Measure", systemImage: "waveform.path.ecg", action: run)
                        .buttonStyle(.glassProminent)
                        .disabled(terms.isEmpty || subreddits.isEmpty)
                }
            }
            Text("Counts come from the Arctic Shift archive, including deleted and removed content. The archive searches text within named communities only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func results(_ trends: RedditTrends) -> some View {
        MetricGrid {
            ForEach(trends.summaries) { summary in
                MetricTile(
                    title: LocalizedStringKey("“\(summary.term)”"),
                    value: summary.total.formatted(),
                    detail: momentumText(summary),
                    systemImage: "number",
                    tint: (summary.momentum ?? 1) > 1.5 ? .red : .accentColor
                )
            }
        }

        InsightCard(title: "Over Time", systemImage: "chart.xyaxis.line") {
            if trends.isNormalized {
                Picker("Show", selection: $showsRate) {
                    Text("Count").tag(false)
                    Text("Per 10,000 items").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            Chart(trends.points) { point in
                LineMark(
                    x: .value("Period", point.date, unit: trends.frequency.component),
                    y: .value(showsRate ? "Per 10,000" : "Count", showsRate ? point.rate ?? 0 : Double(point.count))
                )
                .foregroundStyle(by: .value("Term", point.term))
                .interpolationMethod(.monotone)
            }
            .frame(height: 240)
        }

        ForEach(trends.summaries) { summary in
            InsightCard(title: LocalizedStringKey("Who Says “\(summary.term)” Most"), systemImage: "person.3") {
                if let peak = summary.peak, peak.count > 0 {
                    Text("Peaked \(peak.date.formatted(date: .abbreviated, time: .omitted)) with \(peak.count.formatted()).")
                        .foregroundStyle(.secondary)
                }
                if summary.drivers.isEmpty {
                    Text("No accounts found.")
                        .foregroundStyle(.secondary)
                }
                ForEach(summary.drivers, id: \.key) { driver in
                    HStack {
                        Text(verbatim: "u/\(driver.key)")
                        Spacer()
                        Text(driver.count.formatted())
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button("Open in App", systemImage: "person.crop.circle") {
                            session.openProfiles(driver.key)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
            }
        }

        if !trends.gaps.isEmpty {
            InsightCard(title: "Not Available This Time", systemImage: "icloud.slash") {
                ForEach(trends.gaps, id: \.self) { gap in
                    Text(gap)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func momentumText(_ summary: RedditTrends.TermSummary) -> String? {
        guard let momentum = summary.momentum else { return nil }
        return String(localized: "Latest period \(momentum.formatted(.number.precision(.fractionLength(1))))× its average")
    }

    private func list(_ text: String, limit: Int) -> [String] {
        Array(text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(limit))
    }

    private func run() {
        let terms = terms
        let subreddits = subreddits
        guard !terms.isEmpty, !subreddits.isEmpty else { return }
        let source = source
        let range = range
        let normalizes = normalizes
        trends = nil
        saved = nil
        showsRate = normalizes
        progress = String(localized: "Starting…")
        task = Task {
            do {
                let measured = try await RedditTrends.measure(
                    terms: terms,
                    subreddits: subreddits,
                    source: source,
                    frequency: range.frequency,
                    start: range.start,
                    normalizes: normalizes
                ) { message in
                    await MainActor.run { progress = message }
                }
                withAnimation(Theme.animation) {
                    trends = measured
                }
                log.add(ResearchEntry(
                    kind: .query,
                    title: String(localized: "Trends: \(terms.joined(separator: ", "))"),
                    body: String(localized: "r/\(subreddits.joined(separator: ", r/")); \(String(localized: source.title)); since \(range.start.formatted(date: .abbreviated, time: .omitted)). ")
                        + measured.summaries.map { "“\($0.term)”: \($0.total)" }.joined(separator: "; ")
                ))
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }

    private func saveCSV() {
        guard let trends, let folder = session.outputFolder else { return }
        let file = folder.appending(path: FolderNaming.sanitize("Trends \(trends.terms.joined(separator: " "))") + " \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try trends.csv().write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
