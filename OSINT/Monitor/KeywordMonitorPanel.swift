import Charts
import SwiftUI

/// Watches subreddits for words and phrases and lists every new mention, with notifications.
/// Checks keep running on their schedule after this panel closes, for as long as the app is open.
struct KeywordMonitorPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var monitor = KeywordMonitor.shared
    @State private var term = ""
    @State private var subreddits = ""
    @State private var watchesPosts = true
    @State private var watchesComments = true
    @State private var ruleFilter: MonitorRule.ID?

    private var shownHits: [MonitorHit] {
        monitor.hits.filter { ruleFilter == nil || $0.ruleID == ruleFilter }
    }

    var body: some View {
        HStack(spacing: 0) {
            rulesColumn
                .frame(width: 300)
            Divider()
            hitsColumn
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Every", selection: $monitor.intervalMinutes) {
                    Text("10 min").tag(10)
                    Text("30 min").tag(30)
                    Text("1 hour").tag(60)
                    Text("6 hours").tag(360)
                }
                .fixedSize()
                Button(monitor.isRunning ? "Pause" : "Start Watching", systemImage: monitor.isRunning ? "pause.fill" : "play.fill") {
                    if monitor.isRunning { monitor.stop() } else { monitor.start() }
                }
                .buttonStyle(.glassProminent)
                .disabled(monitor.rules.isEmpty)
                Button("Check Now", systemImage: "arrow.clockwise") {
                    Task { await monitor.checkNow() }
                }
                .disabled(monitor.isChecking || monitor.rules.isEmpty)
            }
        }
    }

    private var rulesColumn: some View {
        Form {
            Section("Watch For") {
                TextField("Word or phrase", text: $term)
                TextField("Subreddits, comma separated", text: $subreddits)
                Toggle("Post titles", isOn: $watchesPosts)
                Toggle("Comments", isOn: $watchesComments)
                Button("Add Rule", systemImage: "plus.circle.fill", action: addRule)
                    .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || subreddits.trimmingCharacters(in: .whitespaces).isEmpty || (!watchesPosts && !watchesComments))
                Text("A subreddit is required, which keeps each check small for the free archive.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Rules") {
                if monitor.rules.isEmpty {
                    Text("No rules yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(monitor.rules) { rule in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Toggle(isOn: Binding(
                                get: { rule.isEnabled },
                                set: { var updated = rule; updated.isEnabled = $0; monitor.update(updated) }
                            )) {
                                Text("“\(rule.term)”")
                                    .bold()
                            }
                            Spacer()
                            Text(monitor.hits.count { $0.ruleID == rule.id }, format: .number)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Text(rule.subreddits.map { "r/\($0)" }.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(rule.lastChecked.map { String(localized: "Checked \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "Not checked yet"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                    .onTapGesture { ruleFilter = ruleFilter == rule.id ? nil : rule.id }
                    .listRowBackground(ruleFilter == rule.id ? Color.accentColor.opacity(0.15) : nil)
                    .contextMenu {
                        Button("Remove", systemImage: "trash", role: .destructive) { monitor.remove(rule.id) }
                    }
                }
            }
            Section("Status") {
                Label(monitor.isRunning ? "Watching every \(monitor.intervalMinutes) minutes" : "Paused", systemImage: monitor.isRunning ? "dot.radiowaves.left.and.right" : "pause.circle")
                    .foregroundStyle(monitor.isRunning ? .green : .secondary)
                    .symbolEffect(.variableColor.iterative, isActive: monitor.isRunning && monitor.isChecking)
                if let lastRun = monitor.lastRun {
                    Text("Last check \(lastRun.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                }
                if let error = monitor.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var hitsColumn: some View {
        VStack(spacing: 0) {
            if !monitor.hits.isEmpty {
                let days = Dictionary(grouping: shownHits) { Calendar.current.startOfDay(for: $0.date) }
                    .map { (day: $0.key, count: $0.value.count) }
                Chart(days, id: \.day) { day in
                    BarMark(x: .value("Day", day.day, unit: .day), y: .value("Mentions", day.count))
                        .foregroundStyle(Color.accentColor.gradient)
                }
                .frame(height: 100)
                .padding()
                HStack {
                    Text("\(monitor.unreadCount) new")
                        .bold()
                    Spacer()
                    Button("Mark All Read") { monitor.markAllRead() }
                    Button("Clear", role: .destructive) { monitor.clearHits() }
                }
                .padding(.horizontal)
                .buttonStyle(.borderless)
            }
            List(shownHits) { hit in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(hit.isUnread ? Color.accentColor : Color.clear)
                        .frame(width: 8, height: 8)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: hit.isComment ? "text.bubble" : "doc.richtext")
                                .foregroundStyle(.tint)
                            Text("u/\(hit.author) in r/\(hit.subreddit)")
                                .bold()
                            Text(hit.date, format: .dateTime.month().day().hour().minute())
                                .foregroundStyle(.secondary)
                            if let rule = monitor.rules.first(where: { $0.id == hit.ruleID }) {
                                Text("“\(rule.term)”")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .font(.caption)
                        Text(hit.text)
                            .font(.callout)
                            .lineLimit(4)
                    }
                }
                .contextMenu {
                    if let url = hit.url {
                        Button("Open on Reddit", systemImage: "safari") { openURL(url) }
                    }
                    Button("Open Author in App", systemImage: "person.crop.circle") {
                        session.openProfiles(hit.author)
                        dismiss()
                    }
                }
            }
            .overlay {
                if shownHits.isEmpty {
                    ContentUnavailableView("No Mentions Yet", systemImage: "dot.radiowaves.left.and.right", description: Text("Add a rule and start watching. New matches appear here and as notifications."))
                }
            }
        }
    }

    private func addRule() {
        let places = subreddits.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).replacing("r/", with: "") }.filter { !$0.isEmpty }
        monitor.add(MonitorRule(term: term.trimmingCharacters(in: .whitespaces), subreddits: places, watchesPosts: watchesPosts, watchesComments: watchesComments))
        term = ""
    }
}
