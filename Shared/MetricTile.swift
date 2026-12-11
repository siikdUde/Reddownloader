import SwiftUI

/// A headline number with a caption, used across the analysis panels.
struct MetricTile: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String?
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .foregroundStyle(tint)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
        .appearEffect(scales: true)
        .accessibilityElement(children: .combine)
    }
}

/// Tiles that wrap into as many columns as fit.
struct MetricGrid<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            content
        }
    }
}

#Preview {
    MetricGrid {
        MetricTile(title: "Next 24 Hours", value: "82%", detail: "Chance of a new post", systemImage: "clock")
        MetricTile(title: "Per Week", value: "4.2", systemImage: "calendar", tint: .orange)
    }
    .padding()
}
