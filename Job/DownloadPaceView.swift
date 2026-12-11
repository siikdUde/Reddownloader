import SwiftUI

/// How fast the download is going and roughly how long is left, refreshed every second.
struct DownloadPaceView: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let pace = pace(at: context.date) {
                Label(pace, systemImage: "gauge.with.dots.needle.67percent")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }

    private func pace(at now: Date) -> String? {
        guard let start = session.downloadStartedAt else { return nil }
        let elapsed = now.timeIntervalSince(start)
        // The first few seconds are mostly page loading, so estimates would jump around.
        guard elapsed > 3, session.completedCount > 0 else { return nil }

        let speed = Int64(Double(session.bytesSaved) / elapsed)
        let speedText = String(localized: "\(speed.formatted(.byteCount(style: .file)))/s")

        let remainingPosts = session.queuedCount - session.completedCount
        guard remainingPosts > 0 else { return speedText }
        let remaining = Duration.seconds(elapsed / Double(session.completedCount) * Double(remainingPosts))
        let remainingText = remaining.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
        return String(localized: "\(speedText) · about \(remainingText) left")
    }
}
