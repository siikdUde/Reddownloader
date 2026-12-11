import SwiftUI

/// How the download's posts have turned out, as a row of colored counts that roll as they change.
struct DownloadBreakdownRow: View {
    let breakdown: DownloadBreakdown

    var body: some View {
        HStack(spacing: 18) {
            item("saved", value: breakdown.saved, systemImage: "checkmark.circle.fill", tint: .green)
            if breakdown.alreadySaved > 0 {
                item("already saved", value: breakdown.alreadySaved, systemImage: "externaldrive.fill.badge.checkmark", tint: .teal)
            }
            item("in progress", value: breakdown.inProgress, systemImage: "arrow.down.circle.fill", tint: .accentColor)
            item("waiting", value: breakdown.waiting, systemImage: "clock.fill", tint: .secondary)
            if breakdown.noImages > 0 {
                item("no images", value: breakdown.noImages, systemImage: "photo.badge.exclamationmark", tint: .orange)
            }
            if breakdown.failed > 0 {
                item("failed", value: breakdown.failed, systemImage: "xmark.octagon.fill", tint: .red)
            }
        }
        .font(.caption)
        .animation(Theme.animation, value: breakdown)
    }

    private func item(_ title: LocalizedStringKey, value: Int, systemImage: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: value)
            Text(value, format: .number)
                .font(.callout)
                .bold()
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            Text(title)
                .foregroundStyle(.secondary)
        }
        .transition(.scale.combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}
