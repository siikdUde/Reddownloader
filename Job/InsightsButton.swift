import SwiftUI

/// Opens charts and an AI summary of the open job.
struct InsightsButton: View {
    @Environment(DownloadSession.self) private var session
    @State private var isShowingInsights = false

    var body: some View {
        Button("Insights", systemImage: "chart.bar.xaxis", action: show)
            .buttonStyle(.glass)
            .help("Charts of when and where posts were made, and a summary of the profile")
            .disabled(session.profile == nil && session.analysis == nil)
            .sheet(isPresented: $isShowingInsights) {
                InsightsView()
                    .presentationDetents([.large])
            }
    }

    private func show() {
        isShowingInsights = true
    }
}
