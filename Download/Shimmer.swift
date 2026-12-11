import SwiftUI

/// A band of light that sweeps across the view over and over, for things that are in progress.
/// Does nothing when inactive or with Reduce Motion on.
struct Shimmer: ViewModifier {
    var isActive = true
    var duration = 1.6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive, !reduceMotion {
            content
                .overlay {
                    TimelineView(.animation) { timeline in
                        let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: duration) / duration
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .white.opacity(0.55), location: 0.5),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: UnitPoint(x: phase * 3 - 1.5, y: 0.3),
                            endPoint: UnitPoint(x: phase * 3 - 0.5, y: 0.7)
                        )
                    }
                    .blendMode(.plusLighter)
                    .mask(content)
                    .allowsHitTesting(false)
                }
        } else {
            content
        }
    }
}

extension View {
    func shimmer(isActive: Bool = true, duration: Double = 1.6) -> some View {
        modifier(Shimmer(isActive: isActive, duration: duration))
    }
}
