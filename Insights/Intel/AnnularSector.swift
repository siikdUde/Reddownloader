import SwiftUI

/// A slice of a ring, from `innerRatio` to `outerRatio` of the radius. The radii animate, so
/// petals can grow outward.
@Animatable
struct AnnularSector: Shape {
    @AnimatableIgnored var startAngle: Angle
    @AnimatableIgnored var endAngle: Angle
    var innerRatio: Double
    var outerRatio: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var path = Path()
        path.addArc(center: center, radius: radius * outerRatio, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        path.addArc(center: center, radius: radius * innerRatio, startAngle: endAngle, endAngle: startAngle, clockwise: true)
        path.closeSubpath()
        return path
    }
}
