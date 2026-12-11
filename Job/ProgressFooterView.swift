import SwiftUI

/// What the download has saved so far, floating over the bottom of the posts. It can open up
/// into a live speed chart and a breakdown of how each post went.
struct ProgressFooterView: View {
    @Environment(DownloadSession.self) private var session
    @State private var isExpanded = false
    /// One reading per second of the current download, newest last.
    @State private var samples: [ThroughputSample] = []

    private static let maxSamples = 60

    var body: some View {
        VStack(spacing: 12) {
            if isExpanded {
                details
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .opacity
                    ))
            }

            summary
        }
        .font(.callout)
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            DownloadProgressBar(progress: progress, isRunning: session.isRunning, tint: statusTint)
                .padding(.horizontal, 22)
                .padding(.bottom, 5)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: isExpanded ? 24 : 40))
        .padding(.bottom, 12)
        .animation(.spring(duration: 0.45, bounce: 0.25), value: isExpanded)
        .animation(Theme.animation, value: session.isRunning)
        .animation(Theme.animation, value: session.imagesSaved)
        .task(id: session.isRunning) {
            await sampleThroughput()
        }
        .accessibilityElement(children: .contain)
    }

    private var summary: some View {
        HStack(spacing: 16) {
            Label {
                Text(statusTitle)
            } icon: {
                Image(systemName: statusSymbol)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce.down.byLayer, options: .repeat(.periodic(delay: 0.6)), isActive: session.isRunning)
            }
            .foregroundStyle(statusTint)

            Text("\(session.imagesSaved) files · \(session.bytesSaved.formatted(.byteCount(style: .file)))")
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(session.imagesSaved)))

            if session.isRunning {
                DownloadPaceView()
            }

            if !session.queue.isEmpty {
                Label("\(session.queue.count) queued", systemImage: "list.bullet")
            }

            if session.canRetry {
                Button("Retry Failed", systemImage: "arrow.clockwise", action: session.retryFailed)
                    .buttonStyle(.bordered)
                    .help("Download the posts that failed or were stopped again")
            }

            Button(isExpanded ? "Hide Details" : "Show Details", systemImage: "chevron.up") {
                isExpanded.toggle()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .help(isExpanded ? "Hide download details" : "Show download speed and a breakdown of each post")
        }
    }

    private var details: some View {
        VStack(spacing: 12) {
            if samples.count > 1 {
                ThroughputChart(samples: samples)
                    .frame(height: 70)
            } else {
                Text(session.isRunning ? "Measuring speed…" : "Speed shows while a download runs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(height: 70)
            }

            DownloadBreakdownRow(breakdown: DownloadBreakdown(statuses: session.links.map { session.displayStatus(for: $0) }))
        }
        .frame(minWidth: 320)
    }

    /// Records how many bytes were saved each second while the download runs. The last run's
    /// readings stay on screen after it stops, and are cleared when the next one starts.
    private func sampleThroughput() async {
        guard session.isRunning else { return }
        samples.removeAll()

        var lastBytes = session.bytesSaved
        while session.isRunning, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            let bytes = session.bytesSaved
            samples.append(ThroughputSample(date: .now, bytesPerSecond: Double(max(bytes - lastBytes, 0))))
            lastBytes = bytes
            if samples.count > Self.maxSamples {
                samples.removeFirst(samples.count - Self.maxSamples)
            }
        }
    }

    private var progress: Double {
        guard session.queuedCount > 0 else { return 0 }
        return Double(session.completedCount) / Double(session.queuedCount)
    }

    private var isFinished: Bool {
        session.completedCount == session.queuedCount
    }

    private var statusTitle: String {
        if session.isRunning {
            return String(localized: "Saving")
        }
        return isFinished ? String(localized: "Finished") : String(localized: "Stopped")
    }

    private var statusSymbol: String {
        if session.isRunning {
            return "arrow.down.circle"
        }
        return isFinished ? "checkmark.circle.fill" : "stop.circle"
    }

    private var statusTint: Color {
        if session.isRunning {
            return .accentColor
        }
        return isFinished ? .green : .primary
    }
}
