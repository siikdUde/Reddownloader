import SwiftUI

/// The swatches the Visual Lab can filter by.
nonisolated enum ColorFamily: String, CaseIterable, Identifiable, Sendable {
    case red, orange, yellow, green, teal, blue, purple, pink, white, gray, black

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .teal: "Teal"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        case .white: "White"
        case .gray: "Gray"
        case .black: "Black"
        }
    }

    var swatch: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .white: .white
        case .gray: .gray
        case .black: .black
        }
    }

    static func hue(_ hue: Double) -> ColorFamily {
        switch hue * 360 {
        case ..<15, 345...: .red
        case ..<45: .orange
        case ..<70: .yellow
        case ..<160: .green
        case ..<195: .teal
        case ..<255: .blue
        case ..<290: .purple
        default: .pink
        }
    }
}
