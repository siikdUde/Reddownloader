import Charts
import SwiftUI

/// A map of what the open user talks about: their archived comments grouped into topics by
/// meaning, with each topic's mood, communities, and rise and fall over time.
struct TopicMapPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var model: TopicModel?
    @State private var topicCount = 8
    @State private var selected: Int?
    @State private var isBuilding = false
    @State private var message: String?

    private var username: String { session.profile?.username ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                HStack {
                    Picker("Topics", selection: $topicCount) {
                        ForEach([4, 6, 8, 10, 12], id: \.self) { Text("\($0) topics").tag($0) }
                    }
                    .fixedSize()
                    if isBuilding {
                        ProgressView()
                            .controlSize(.small)
                        Text("Reading meaning…")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let model {
                        Text("\(model.points.count) comments mapped")
                            .foregroundStyle(.secondary)
                    }
                }
                if let message {
                    ContentUnavailableView("Can’t Map Topics", systemImage: "circle.hexagongrid", description: Text(message))
                } else if let model {
                    mapCard(model)
                    trendCard(model)
                    ForEach(model.topics) { topic in
                        topicCard(topic)
                    }
                }
            }
            .padding()
        }
        .task(id: topicCount) {
            await build()
        }
    }

    private func color(_ topic: Int) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .red, .yellow, .indigo, .brown, .mint, .cyan]
        return palette[topic % palette.count]
    }

    private func label(_ id: Int) -> String {
        model?.topics.first { $0.id == id }?.label ?? "Topic \(id + 1)"
    }

    private func mapCard(_ model: TopicModel) -> some View {
        InsightCard(title: "Topic Map", systemImage: "circle.hexagongrid") {
            Chart(model.points) { point in
                PointMark(x: .value("x", point.x), y: .value("y", point.y))
                    .foregroundStyle(color(point.topic).opacity(selected == nil || selected == point.topic ? 0.85 : 0.12))
                    .symbolSize(selected == point.topic ? 40 : 18)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 320)
            Text("Each dot is a comment; nearby dots mean similar things. Click a topic below to highlight it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func trendCard(_ model: TopicModel) -> some View {
        let points = model.topics.flatMap { topic in topic.months.map { (topic: topic.id, month: $0.month, count: $0.count) } }
        return InsightCard(title: "Topics Over Time", systemImage: "chart.bar.xaxis") {
            Chart(points.indices, id: \.self) { index in
                let point = points[index]
                BarMark(x: .value("Month", point.month, unit: .month), y: .value("Comments", point.count))
                    .foregroundStyle(color(point.topic))
            }
            .frame(height: 180)
        }
    }

    private func topicCard(_ topic: TopicModel.Topic) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(color(topic.id))
                    .frame(width: 12, height: 12)
                Text(topic.label.isEmpty ? "Topic \(topic.id + 1)" : topic.label)
                    .font(.headline)
                Spacer()
                Text("\(topic.size) comments")
                    .foregroundStyle(.secondary)
                Label(topic.sentiment > 0.15 ? "Positive" : topic.sentiment < -0.15 ? "Negative" : "Neutral",
                      systemImage: topic.sentiment > 0.15 ? "face.smiling" : topic.sentiment < -0.15 ? "cloud.rain" : "minus.circle")
                    .foregroundStyle(topic.sentiment > 0.15 ? .green : topic.sentiment < -0.15 ? .red : .secondary)
                    .help("Average sentiment \(topic.sentiment.formatted(.number.precision(.fractionLength(2))))")
            }
            Text("Words: \(topic.keywords.joined(separator: ", "))")
                .font(.callout)
            if !topic.communities.isEmpty {
                Text("Mostly in \(topic.communities.map { "r/\($0)" }.joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(topic.examples) { comment in
                HStack(alignment: .top) {
                    Text("“\(comment.body.prefix(220))”")
                        .font(.callout)
                        .italic()
                        .lineLimit(3)
                    Spacer()
                    if let url = comment.permalink {
                        Button("Open", systemImage: "safari") { openURL(url) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.panelRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(color(topic.id), lineWidth: selected == topic.id ? 2 : 0)
        }
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(Theme.animation) {
                selected = selected == topic.id ? nil : topic.id
            }
        }
    }

    private func build() async {
        guard let comments = ResearchData.comments(for: username) else {
            message = String(localized: "Read this account’s comments in Comment Explorer first.")
            return
        }
        isBuilding = true
        message = nil
        let count = topicCount
        do {
            let built = try await Task.detached { try TopicModel.build(comments, topicCount: count) }.value
            withAnimation(Theme.animation) {
                model = built
            }
        } catch {
            message = error.localizedDescription
        }
        isBuilding = false
    }
}
