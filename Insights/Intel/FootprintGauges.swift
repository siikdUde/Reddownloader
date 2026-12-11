import SwiftUI

/// What became of the user's posts: still up, hidden, removed by moderators, or deleted by them,
/// as rings that fill in when they appear.
struct FootprintGauges: View {
    let intel: ProfileIntel

    @State private var isRevealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                gauge("Still up", share: intel.survivalShare, tint: VisibilityPalette.color(for: .visible))
                gauge("Hidden", share: intel.hiddenShare, tint: VisibilityPalette.color(for: .hidden))
                gauge("Removed", share: intel.removedShare, tint: VisibilityPalette.color(for: .removed))
                gauge("Deleted", share: intel.deletedShare, tint: VisibilityPalette.color(for: .deleted))
            }
            .frame(maxWidth: .infinity)

            if let mostRemoved = intel.mostRemovedIn {
                Label {
                    Text("Moderators removed the most in **r/\(mostRemoved.name)** (\(mostRemoved.count))")
                } icon: {
                    Image(systemName: "shield.slash")
                        .foregroundStyle(VisibilityPalette.color(for: .removed))
                }
                .font(.callout)
            }
            if intel.deletedShare >= 0.25 {
                Label("Deletes a lot of what they post, which can mean they clean up their history.", systemImage: "eraser")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            withAnimation(.spring(duration: 1, bounce: 0.2).delay(0.15)) {
                isRevealed = true
            }
        }
    }

    private func gauge(_ title: LocalizedStringKey, share: Double, tint: Color) -> some View {
        VStack(spacing: 6) {
            Gauge(value: isRevealed ? share : 0) {
                EmptyView()
            } currentValueLabel: {
                Text(IntelFormat.percent(share))
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(tint)
            .scaleEffect(1.15)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(IntelFormat.percent(share))
    }
}
