import SwiftUI

/// A profile summary's overview, themes, and rhythm, showing each part as soon as it arrives.
struct SummaryContent: View {
    let summary: ProfileSummary.PartiallyGenerated

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let overview = summary.overview {
                Text(overview)
                    .contentTransition(.opacity)
            }
            if let themes = summary.themes, !themes.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(themes, id: \.self) { theme in
                        Text(theme)
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.tint.quaternary, in: .capsule)
                    }
                }
            }
            if let rhythm = summary.rhythm {
                Label(rhythm, systemImage: "calendar")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
