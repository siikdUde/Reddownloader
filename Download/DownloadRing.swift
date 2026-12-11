import SwiftUI

/// The ring around the download button: a gradient arc with a glowing head that fills as posts
/// finish, and a comet that orbits outside it while the download runs.
struct DownloadRing: View {
    let progress: Double
    let isRunning: Bool
    let tint: Color
    /// Thickens the ring and brightens its glow, e.g. while the pointer is over the button.
    var isHighlighted = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var lineWidth: Double {
        Theme.ringLineWidth + (isHighlighted ? 1.5 : 0)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.35), tint, tint.mix(with: .white, by: 0.35)],
                        center: .center,
                        startAngle: .zero,
                        endAngle: .degrees(360 * max(clampedProgress, 0.01))
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .shadow(color: tint.opacity(isHighlighted ? 0.8 : 0.45), radius: isHighlighted ? 8 : 4)
                .overlay {
                    if clampedProgress > 0, clampedProgress < 1 {
                        head
                    }
                }

            if isRunning, !reduceMotion {
                orbit
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .rotationEffect(.degrees(-90))
        .animation(Theme.animation, value: clampedProgress)
        .animation(.spring(duration: 0.35, bounce: 0.4), value: isHighlighted)
        .animation(Theme.animation, value: isRunning)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(clampedProgress, format: .percent.precision(.fractionLength(0))))
    }

    /// A bright dot riding the end of the arc. The arc starts at the trailing edge (before the
    /// ring's quarter turn), so the dot sits there and is rotated, which lets it glide with the arc.
    private var head: some View {
        let size = lineWidth * 0.8
        return Circle()
            .fill(.white)
            .frame(width: size, height: size)
            .shadow(color: tint, radius: 5)
            .offset(x: size / 2)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .rotationEffect(.degrees(360 * clampedProgress))
    }

    /// A short fading tail circling just outside the ring, so a running download always looks alive.
    private var orbit: some View {
        TimelineView(.animation) { timeline in
            let degrees = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) / 2 * 360
            Circle()
                .trim(from: 0, to: 0.22)
                .stroke(
                    AngularGradient(colors: [.clear, tint.opacity(0.9)], center: .center, startAngle: .zero, endAngle: .degrees(0.22 * 360)),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
                .padding(-7)
                .rotationEffect(.degrees(degrees))
        }
    }
}

#Preview {
    HStack(spacing: 40) {
        DownloadRing(progress: 0.62, isRunning: true, tint: .accentColor)
        DownloadRing(progress: 0.3, isRunning: true, tint: .accentColor, isHighlighted: true)
        DownloadRing(progress: 1, isRunning: false, tint: .green)
    }
    .frame(height: Theme.ringSize)
    .padding(40)
}
