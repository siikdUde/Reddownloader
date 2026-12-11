import SwiftUI

/// The sparks of a ``CompletionBurst``: dots on evenly spaced rays that fly past the view's edge
/// and fade. Each ray reaches a little differently so the ring looks organic.
struct BurstSparks: View {
    /// From 0, at the view's edge, to 1, fully spread and faded.
    let spread: Double
    let tint: Color

    private static let sparkCount = 18
    /// How far past the view's edge the sparks fly.
    private static let reach = 44.0

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let edge = size.width / 2 - Self.reach
            for index in 0..<Self.sparkCount {
                let angle = Double(index) / Double(Self.sparkCount) * 2 * .pi
                let jitter = 0.75 + 0.25 * sin(Double(index) * 2.7)
                let distance = edge + Self.reach * spread * jitter
                let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
                let dotSize = 5 * (1 - spread) + 1
                let color = index.isMultiple(of: 3) ? Color.white : tint
                context.fill(
                    Path(ellipseIn: CGRect(x: point.x - dotSize / 2, y: point.y - dotSize / 2, width: dotSize, height: dotSize)),
                    with: .color(color.opacity(1 - spread))
                )
            }
        }
        .padding(-Self.reach)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
