import Charts
import SwiftUI

/// Every member's posting on one timeline, plus the communities more than one member uses.
struct CaseTimelineView: View {
    let signatures: [AccountSignature]

    @State private var selectedMonth: Date?

    private struct Point: Identifiable {
        let user: String
        let month: Date
        let count: Int
        var id: String { user + "\(month.timeIntervalSince1970)" }
    }

    private var points: [Point] {
        signatures.flatMap { signature in
            signature.monthly.map { Point(user: "u/\(signature.username)", month: $0.key, count: $0.value) }
        }
        .sorted { $0.month < $1.month }
    }

    /// Communities used by two or more members, most shared first.
    private var sharedCommunities: [(name: String, members: [String])] {
        var users: [String: [String]] = [:]
        for signature in signatures {
            for community in signature.communities {
                users[community, default: []].append(signature.username)
            }
        }
        return users.filter { $0.value.count > 1 }
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .prefix(30)
            .map { ($0.key, $0.value) }
    }

    var body: some View {
        if signatures.isEmpty {
            ContentUnavailableView("No Activity Yet", systemImage: "chart.xyaxis.line", description: Text("Add users who have been opened before to see them on one timeline."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    InsightCard(title: "Posts per Month", systemImage: "chart.xyaxis.line") {
                        Chart(points) { point in
                            LineMark(x: .value("Month", point.month, unit: .month), y: .value("Posts", point.count))
                                .foregroundStyle(by: .value("User", point.user))
                                .interpolationMethod(.monotone)
                                .symbol(by: .value("User", point.user))
                            if let selectedMonth {
                                RuleMark(x: .value("Month", selectedMonth, unit: .month))
                                    .foregroundStyle(.secondary.opacity(0.3))
                            }
                        }
                        .chartXSelection(value: $selectedMonth)
                        .chartLegend(position: .bottom, alignment: .leading)
                        .frame(height: 260)
                        if let selectedMonth {
                            Text(monthSummary(selectedMonth))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !sharedCommunities.isEmpty {
                        InsightCard(title: "Shared Communities", systemImage: "person.3.sequence") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(sharedCommunities, id: \.name) { community in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text("r/\(community.name)")
                                            .bold()
                                        Spacer()
                                        Text(community.members.map { "u/\($0)" }.formatted(.list(type: .and)))
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.trailing)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
        }
    }

    private func monthSummary(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let month = calendar.dateInterval(of: .month, for: date)?.start else { return "" }
        let parts = points.filter { $0.month == month }.map { "\($0.user) \($0.count)" }
        return "\(IntelFormat.month(month)): " + (parts.isEmpty ? String(localized: "no posts") : parts.joined(separator: ", "))
    }
}
