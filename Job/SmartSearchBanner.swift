import SwiftUI

/// Shows on-device image analysis as it runs, or offers to run it for files saved earlier.
struct SmartSearchBanner: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        let smartSearch = session.smartSearch

        if smartSearch.isAnalyzing {
            HStack(spacing: 12) {
                ProgressRing(progress: smartSearch.progress, tint: .indigo)
                    .frame(width: Theme.smallRingSize, height: Theme.smallRingSize)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Looking at your images…")
                        .font(.headline)
                    Text("\(smartSearch.analyzedCount) of \(smartSearch.totalCount) posts · on this device, nothing is uploaded")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Button("Stop", systemImage: "stop.fill", action: smartSearch.cancel)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
            }
            .bannerStyle()
        } else if !smartSearch.hasInsights, canAnalyze {
            HStack(spacing: 12) {
                Label("Search inside your images for things like “dog” or “sunset”, and find the best shots.", systemImage: "sparkle.magnifyingglass")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Analyze Images", systemImage: "sparkles", action: session.analyzeSavedMedia)
                    .buttonStyle(.bordered)
                    .tint(.indigo)
            }
            .bannerStyle()
        }
    }

    /// Only offered once something has been saved and nothing is downloading.
    private var canAnalyze: Bool {
        guard !session.isRunning, let folder = session.jobFolder else { return false }
        return FileManager.default.fileExists(atPath: folder.path(percentEncoded: false))
    }
}

private extension View {
    func bannerStyle() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.cardRadius))
    }
}
