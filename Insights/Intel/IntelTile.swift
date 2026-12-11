import SwiftUI

/// One finding in the Behavior Profile. Click or tap it to flip it over and see how it was worked out.
struct IntelTile: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String?
    let systemImage: String
    var tint: Color = Theme.redditTint
    /// How the number was worked out, shown on the back.
    let explanation: LocalizedStringKey
    /// Fills a small meter on the front, e.g. for a share or confidence.
    var meter: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFlipped = false

    private static let height = 128.0

    var body: some View {
        Button(action: flip) {
            ZStack {
                front
                    .opacity(isFlipped ? 0 : 1)
                back
                    .opacity(isFlipped ? 1 : 0)
                    // Pre-flipped, so it reads the right way round once the tile turns.
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
            }
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
            .padding(14)
            .background(tint.opacity(isFlipped ? 0.16 : 0.07), in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .strokeBorder(tint.opacity(isFlipped ? 0.5 : 0.15), lineWidth: 1)
            }
            .rotation3DEffect(.degrees(isFlipped && !reduceMotion ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .contentShape(.rect(cornerRadius: Theme.cardRadius))
        }
        .buttonStyle(.plain)
        .pointerTilt(maxDegrees: 8, cornerRadius: Theme.cardRadius)
        .sensoryFeedback(.selection, trigger: isFlipped)
        .accessibilityLabel(Text(title))
        .accessibilityValue(isFlipped ? Text(explanation) : Text(verbatim: [value, detail].compactMap(\.self).joined(separator: ", ")))
        .accessibilityHint(isFlipped ? Text("Shows the finding") : Text("Explains how this was worked out"))
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: isFlipped)

            Spacer(minLength: 0)

            Text(value)
                .font(.title2)
                .bold()
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())

            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if let meter {
                IntelMeter(value: meter, tint: tint)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var back: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("How it’s worked out", systemImage: "info.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func flip() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.25)) {
            isFlipped.toggle()
        }
    }
}
