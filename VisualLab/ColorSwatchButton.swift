import SwiftUI

/// A round color swatch that toggles a color filter.
struct ColorSwatchButton: View {
    let family: ColorFamily
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Circle()
                .fill(family.swatch.gradient)
                .frame(width: 22, height: 22)
                .overlay {
                    Circle()
                        .strokeBorder(isOn ? Color.primary : Color.secondary.opacity(0.4), lineWidth: isOn ? 2.5 : 1)
                }
                .overlay {
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.caption)
                            .bold()
                            .foregroundStyle(family == .white || family == .yellow ? .black : .white)
                    }
                }
                .scaleEffect(isOn ? 1.15 : 1)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.3, bounce: 0.4), value: isOn)
        .help(Text(family.title))
        .accessibilityLabel(Text(family.title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
