import SwiftUI

/// Brings a post's card to life during a download: a glowing border races around it while it
/// downloads, and it pops with a colored flash when it lands, green if files were saved, orange or red if not.
struct DownloadingCardEffect: ViewModifier {
    let status: LinkStatus
    let cornerRadius: Double
    /// Off when the user turns card effects off in Settings.
    var isEnabled = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bumped each time this post finishes downloading.
    @State private var landedCount = 0

    private var isWorking: Bool {
        isEnabled && status == .working
    }

    func body(content: Content) -> some View {
        // Read up front, since the keyframe closure below isn't on the main actor.
        let tint = landedTint

        return content
            .overlay {
                if isWorking {
                    racingBorder
                        .transition(.opacity)
                }
            }
            .keyframeAnimator(initialValue: BurstFrame(), trigger: landedCount) { view, frame in
                view
                    .scaleEffect(frame.scale)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .fill(tint.opacity(0.18 * frame.glow))
                            .strokeBorder(tint.opacity(frame.glow), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(reduceMotion ? 1 : 1.04, duration: 0.15, spring: .snappy)
                    SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                }
                KeyframeTrack(\.glow) {
                    LinearKeyframe(1, duration: 0.1)
                    LinearKeyframe(0, duration: 0.8)
                }
            }
            .animation(Theme.animation, value: isWorking)
            .onChange(of: status) { old, new in
                // A stopped download just goes quiet; anything else that finishes gets a flash.
                if isEnabled, old == .working, new != .cancelled {
                    landedCount += 1
                }
            }
    }

    /// A bright arc chasing itself around the card's edge, over a soft glow.
    private var racingBorder: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let degrees = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8 * 360
            let gradient = AngularGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .accentColor.opacity(0.2), location: 0.55),
                    .init(color: .accentColor, location: 0.9),
                    .init(color: .white, location: 0.97),
                    .init(color: .clear, location: 1)
                ],
                center: .center,
                angle: .degrees(degrees)
            )
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(gradient, lineWidth: 2)
                .shadow(color: .accentColor.opacity(0.5), radius: 6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var landedTint: Color {
        switch status {
        case .finished(let saved, _, _, _, _): saved > 0 ? .green : .orange
        case .noImages: .orange
        case .failed: .red
        default: .secondary
        }
    }
}

extension View {
    func downloadingCardEffect(_ status: LinkStatus, cornerRadius: Double = Theme.cardRadius, isEnabled: Bool = true) -> some View {
        modifier(DownloadingCardEffect(status: status, cornerRadius: cornerRadius, isEnabled: isEnabled))
    }
}
