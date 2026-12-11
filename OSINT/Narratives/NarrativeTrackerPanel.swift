import Charts
import SwiftUI

/// Follows chosen words and phrases across every saved account over time: who used them first,
/// who uses them most, where, and which terms travel together. Also surfaces phrases that
/// suddenly became common, an early sign of a new talking point.
struct NarrativeTrackerPanel: View {
    @Environment(DownloadSession.self) private var session

    @AppStorage("narrativeTerms") private var termsText = ""
    @State private var includesComments = true
    @State private var corpus: [CorpusEntry] = []
    @State private var analysis: NarrativeAnalysis?
    @State private var isLoading = true
    @State private var saved: URL?

    private var terms: [String] {
        termsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                InsightCard(title: "Terms to Track", systemImage: "text.magnifyingglass") {
                    TextField("Words or phrases, separated by commas", text: $termsText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(run)
                    Toggle("Include archived comments (from Comment Explorer)", isOn: $includesComments)
                    HStack {
                        Button("Track", systemImage: "chart.line.uptrend.xyaxis", action: run)
                            .buttonStyle(.glassProminent)
                            .disabled(isLoading || corpus.isEmpty)
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("\(corpus.count) posts and comments from \(Set(corpus.map(\.username)).count) saved accounts")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let analysis {
                    if !analysis.series.isEmpty {
                        trendCard(analysis)
                        ForEach(analysis.series) { series in
                            termCard(series, analysis: analysis)
                        }
                    }
                    emergingCard(analysis)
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
                    .disabled(analysis?.series.isEmpty ?? true)
            }
        }
        .task(id: includesComments) {
            isLoading = true
            corpus = await NarrativeAnalysis.corpus(includesComments: includesComments)
            isLoading = false
            run()
        }
    }

    private func trendCard(_ analysis: NarrativeAnalysis) -> some View {
        let points = analysis.series.flatMap { series in series.months.map { (term: series.term, month: $0.month, count: $0.count) } }
        return InsightCard(title: "Mentions per Month", systemImage: "chart.xyaxis.line") {
            Chart(points.indices, id: \.self) { index in
                let point = points[index]
                LineMark(x: .value("Month", point.month, unit: .month), y: .value("Mentions", point.count))
                    .foregroundStyle(by: .value("Term", point.term))
                    .symbol(by: .value("Term", point.term))
                    .interpolationMethod(.monotone)
            }
            .frame(height: 220)
        }
    }

    private func termCard(_ series: NarrativeAnalysis.TermSeries, analysis: NarrativeAnalysis) -> some View {
        InsightCard(title: "“\(series.term)” · \(series.total) mentions", systemImage: "quote.opening") {
            if series.total == 0 {
                Text("Not used by any saved account.")
                    .foregroundStyle(.secondary)
            } else {
                if let first = series.firstUse {
                    Label("First used by u/\(first.user) on \(first.date.formatted(date: .long, time: .shortened))", systemImage: "flag")
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Accounts")
                            .font(.subheadline.bold())
                        ForEach(series.accounts.prefix(8), id: \.name) { account in
                            HStack {
                                Text("u/\(account.name)")
                                Spacer()
                                Text(account.count, format: .number)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Where")
                            .font(.subheadline.bold())
                        ForEach(series.communities.prefix(8), id: \.name) { community in
                            HStack {
                                Text("r/\(community.name)")
                                Spacer()
                                Text(community.count, format: .number)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let partners = analysis.together[series.term], !partners.isEmpty {
                    Text("Appears with: " + partners.sorted { $0.value > $1.value }.map { "“\($0.key)” (\($0.value))" }.joined(separator: ", "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func emergingCard(_ analysis: NarrativeAnalysis) -> some View {
        InsightCard(title: "New Phrases in the Last 30 Days", systemImage: "sparkles") {
            if analysis.emerging.isEmpty {
                Text("No phrase has suddenly become common across several accounts.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Used by at least two accounts and at least three times as often as before. Click one to track it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(analysis.emerging) { phrase in
                    Button {
                        termsText = (terms + [phrase.phrase]).joined(separator: ", ")
                        run()
                    } label: {
                        HStack {
                            Text(phrase.phrase)
                            Spacer()
                            Text("\(phrase.recent) recent · \(phrase.before) before · \(phrase.accounts) accounts")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func run() {
        let corpus = corpus
        let terms = terms
        Task {
            let result = await Task.detached { NarrativeAnalysis.run(corpus, terms: terms) }.value
            withAnimation(Theme.animation) {
                analysis = result
            }
        }
    }

    private func saveCSV() {
        guard let analysis, let folder = session.outputFolder else { return }
        let format = Date.ISO8601FormatStyle().year().month()
        var lines = ["term,month,mentions"]
        for series in analysis.series {
            for month in series.months {
                lines.append("\(ResearchCache.csvField(series.term)),\(format.format(month.month)),\(month.count)")
            }
        }
        lines.append("")
        lines.append("term,account,mentions")
        for series in analysis.series {
            for account in series.accounts {
                lines.append("\(ResearchCache.csvField(series.term)),\(account.name),\(account.count)")
            }
        }
        let file = folder.appending(path: "Narratives \(Date.now.formatted(.iso8601.year().month().day())).csv")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
