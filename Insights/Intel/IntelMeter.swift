import SwiftUI

/// A thin bar for a share from 0 to 1, which fills in when it first appears.
struct IntelMeter: View {
    let value: Double
    let tint: Color

    @State private var isRevealed = false

    var body: some View {
        Capsule()
            .fill(tint.opacity(0.15))
            .overlay {
                Capsule()
                    .fill(tint.gradient)
                    .scaleEffect(x: isRevealed ? min(max(value, 0.02), 1) : 0.02, anchor: .leading)
            }
            .frame(height: 5)
            .onAppear {
                withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.15)) {
                    isRevealed = true
                }
            }
            .accessibilityHidden(true)
    }
}
