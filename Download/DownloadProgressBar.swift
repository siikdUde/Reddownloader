import SwiftUI

/// A thin glowing bar that fills as posts finish, with light streaming along it while the download runs.
struct DownloadProgressBar: View {
    let progress: Double
    let isRunning: Bool
    let tint: Color

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay {
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.6), tint], startPoint: .leading, endPoint: .trailing))
                    .shimmer(isActive: isRunning, duration: 1.4)
                    .scaleEffect(x: min(max(progress, 0), 1), anchor: .leading)
                    .shadow(color: tint.opacity(0.6), radius: 4)
            }
            .frame(height: 4)
            .animation(Theme.animation, value: progress)
            .accessibilityHidden(true)
    }
}
