import SwiftUI

/// Sparks that fly out of a view and fade, with the view itself bouncing, each time `trigger` changes.
/// With Reduce Motion on, only a soft glow fades in and out.
struct CompletionBurst: ViewModifier {
    let trigger: Int
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Read up front, since the keyframe closures below aren't on the main actor.
        let tint = tint
        let showsSparks = !reduceMotion
        let peakScale = reduceMotion ? 1 : 1.18

        return content
            .keyframeAnimator(initialValue: BurstFrame(), trigger: trigger) { view, frame in
                view
                    .scaleEffect(frame.scale)
                    .background {
                        Circle()
                            .fill(tint.opacity(0.5 * frame.glow))
                            .blur(radius: 14)
                            .scaleEffect(1.4)
                    }
                    .overlay {
                        if showsSparks, frame.spread > 0, frame.spread < 1 {
                            BurstSparks(spread: frame.spread, tint: tint)
                        }
                    }
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    SpringKeyframe(peakScale, duration: 0.18, spring: .snappy)
                    SpringKeyframe(1, duration: 0.6, spring: .bouncy(extraBounce: 0.2))
                }
                KeyframeTrack(\.spread) {
                    MoveKeyframe(0.001)
                    CubicKeyframe(1, duration: 0.9)
                }
                KeyframeTrack(\.glow) {
                    LinearKeyframe(1, duration: 0.15)
                    LinearKeyframe(0, duration: 0.9)
                }
            }
    }
}

extension View {
    func completionBurst(trigger: Int, tint: Color) -> some View {
        modifier(CompletionBurst(trigger: trigger, tint: tint))
    }
}
