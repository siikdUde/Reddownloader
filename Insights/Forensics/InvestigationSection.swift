import SwiftUI

/// The forensic part of Insights: what was taken down, the account's history as events, and
/// whether the posting looks automated.
struct InvestigationSection: View {
    let forensics: ProfileForensics
    /// Shows a post in the inspector.
    let inspect: (PostLink.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Investigation", systemImage: "magnifyingglass.circle.fill")
                    .font(.title2)
                    .bold()
                Text("Recovered titles, the account’s history, and posting patterns, all from public and archived metadata.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !forensics.takenDown.isEmpty {
                InsightCard(title: "Taken Down (\(forensics.takenDown.count))", systemImage: "trash.slash") {
                    TakedownPanel(forensics: forensics, inspect: inspect)
                }
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Theme.sourceCardWidth), spacing: Theme.cardSpacing, alignment: .top)],
                spacing: Theme.cardSpacing
            ) {
                if !forensics.events.isEmpty {
                    InsightCard(title: "Account History", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                        EventTimeline(events: forensics.events)
                    }
                }
                InsightCard(title: "Automation & Spam Signals", systemImage: "gearshape.2") {
                    AutomationCard(signals: forensics.automation, repeatedTitles: forensics.repeatedTitles)
                }
            }
        }
    }
}

#Preview {
    ScrollView {
        InvestigationSection(forensics: ProfileForensics(profile: .sample)) { _ in }
            .padding()
    }
    .frame(width: 780, height: 1100)
}
