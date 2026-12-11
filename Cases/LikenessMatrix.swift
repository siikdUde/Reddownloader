import Charts
import SwiftUI

/// How alike every pair of case members is, as a heatmap. Hover a square for the breakdown.
struct LikenessMatrix: View {
    let signatures: [AccountSignature]

    @State private var hovered: (String, String)?

    private struct Cell: Identifiable {
        let row: String
        let column: String
        let likeness: AccountSignature.Likeness?
        var id: String { row + "|" + column }
    }

    private var cells: [Cell] {
        signatures.flatMap { row in
            signatures.map { column in
                Cell(row: "u/\(row.username)", column: "u/\(column.username)", likeness: row.id == column.id ? nil : row.likeness(to: column))
            }
        }
    }

    var body: some View {
        if signatures.count < 2 {
            ContentUnavailableView("Add More Users", systemImage: "square.grid.3x3", description: Text("Add at least two users who have been opened before to compare them."))
        } else {
            let cells = cells
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    Chart(cells) { cell in
                        RectangleMark(x: .value("User", cell.column), y: .value("Compared with", cell.row))
                            .foregroundStyle(color(for: cell))
                            .cornerRadius(4)
                            .annotation(position: .overlay) {
                                if let likeness = cell.likeness {
                                    Text(IntelFormat.percent(likeness.score))
                                        .font(.caption)
                                        .bold()
                                        .foregroundStyle(likeness.score > 0.5 ? .white : .primary)
                                }
                            }
                    }
                    .chartXAxis {
                        AxisMarks { _ in
                            AxisValueLabel(orientation: .verticalReversed)
                        }
                    }
                    .chartOverlay { proxy in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(.rect)
                            .onContinuousHover { phase in
                                if case .active(let location) = phase, let pair: (String, String) = proxy.value(at: location) {
                                    hovered = pair
                                } else {
                                    hovered = nil
                                }
                            }
                    }
                    .frame(height: max(220, Double(signatures.count) * 56))

                    breakdown
                    strongestPairs(cells)

                    Label("Likeness compares communities, daily rhythm, vocabulary, time zone, and weekly pattern. A high score is a reason to look closer, not proof that accounts are linked.", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
        }
    }

    @ViewBuilder
    private var breakdown: some View {
        if let hovered, hovered.0 != hovered.1,
           let first = signatures.first(where: { "u/\($0.username)" == hovered.0 }),
           let second = signatures.first(where: { "u/\($0.username)" == hovered.1 }) {
            let likeness = second.likeness(to: first)
            VStack(alignment: .leading, spacing: 8) {
                Text("\(hovered.0) and \(hovered.1): \(IntelFormat.percent(likeness.score)) alike")
                    .font(.headline)
                HStack(spacing: 16) {
                    part("Communities", likeness.communities)
                    part("Rhythm", likeness.rhythm)
                    part("Vocabulary", likeness.vocabulary)
                    part("Same days", likeness.sameDays)
                }
            }
            .padding(Theme.cardPadding)
            .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
            .transition(.opacity)
        }
    }

    private func part(_ title: LocalizedStringKey, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            IntelMeter(value: value, tint: value > 0.6 ? .red : value > 0.3 ? .orange : .teal)
                .frame(width: 90)
            Text(IntelFormat.percent(value))
                .font(.callout)
                .monospacedDigit()
        }
    }

    private func strongestPairs(_ cells: [Cell]) -> some View {
        let pairs = cells
            .filter { $0.row < $0.column }
            .compactMap { cell in cell.likeness.map { (cell, $0.score) } }
            .sorted { $0.1 > $1.1 }
            .prefix(5)

        return InsightCard(title: "Most Alike", systemImage: "link") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(pairs), id: \.0.id) { pair in
                    HStack {
                        Text("\(pair.0.row) ↔ \(pair.0.column)")
                        Spacer()
                        Text(IntelFormat.percent(pair.1))
                            .bold()
                            .monospacedDigit()
                    }
                    IntelMeter(value: pair.1, tint: pair.1 > 0.6 ? .red : .orange)
                }
            }
        }
    }

    private func color(for cell: Cell) -> Color {
        guard let likeness = cell.likeness else { return Color.secondary.opacity(0.15) }
        return Color.red.opacity(0.12 + 0.88 * likeness.score)
    }
}
