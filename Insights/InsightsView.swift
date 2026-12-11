import SwiftUI

/// Charts and an on-device summary of the open job: when a user posted, where, what's gone,
/// and, for CSVs, which sites the links point to.
struct InsightsView: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var shareImage: Image?
    @State private var intel: ProfileIntel?
    @State private var forensics: ProfileForensics?
    /// Bumped each time a report is saved, to bounce the button.
    @State private var reportSaves = 0
    @State private var isComparing = false
    @AppStorage(AppPreferences.keywordCountKey) private var keywordCount = AppPreferences.keywordCountDefault

    var body: some View {
        NavigationStack {
            ScrollView {
                if let profile = session.profile {
                    ProfileInsights(stats: ProfileStats(profile: profile), intel: intel, forensics: forensics, inspect: inspect)
                } else if let analysis = session.analysis {
                    InsightCard(title: "Sites", systemImage: "globe") {
                        HostChart(hosts: analysis.hosts)
                    }
                    .padding()
                }
            }
            .navigationTitle(Text("Insights: \(session.jobTitle)"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm, action: close)
                }
                if session.profile != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Compare", systemImage: "person.2.badge.gearshape", action: compare)
                            .help("Compare this user with another user loaded this session")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Save Report", systemImage: "doc.text.magnifyingglass", action: saveReport)
                            .help("Write these findings as a Markdown report into the user’s download folder")
                            .symbolEffect(.bounce, value: reportSaves)
                    }
                }
                if let shareImage {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: shareImage, preview: SharePreview(Text("\(session.jobTitle) Insights"), image: shareImage))
                    }
                }
            }
            .sheet(isPresented: $isComparing) {
                CompareAccountsView()
            }
            .task(id: keywordCount) {
                renderShareImage()
                guard let profile = session.profile else { return }
                let findings = await Self.analyze(profile, keywordLimit: keywordCount)
                withAnimation(Theme.animation) {
                    intel = findings.intel
                    forensics = findings.forensics
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 620, idealWidth: 760, minHeight: 560, idealHeight: 720)
        #endif
    }

    /// Draws the shareable card once, since the charts don't change while the sheet is open.
    private func renderShareImage() {
        guard let profile = session.profile else { return }
        let renderer = ImageRenderer(content: InsightsShareCard(stats: ProfileStats(profile: profile)))
        renderer.scale = displayScale
        if let cgImage = renderer.cgImage {
            shareImage = Image(decorative: cgImage, scale: displayScale)
        }
    }

    private func compare() {
        isComparing = true
    }

    private func saveReport() {
        if session.saveProfileReport() {
            reportSaves += 1
        }
    }

    /// Works out the Behavior Profile and Investigation findings away from the main actor, since
    /// large profiles have thousands of posts to go through.
    @concurrent
    private static func analyze(_ profile: RedditProfile, keywordLimit: Int) async -> (intel: ProfileIntel, forensics: ProfileForensics) {
        (ProfileIntel(profile: profile, keywordLimit: keywordLimit), ProfileForensics(profile: profile))
    }

    /// Closes Insights and shows the post in the job's inspector.
    private func inspect(_ id: PostLink.ID) {
        session.inspectedLinkID = id
        dismiss()
    }

    private func close() {
        dismiss()
    }
}
