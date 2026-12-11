import SwiftUI

/// How much to trust an estimate worked out from posting patterns.
nonisolated enum IntelConfidence: Int, Comparable, Sendable {
    case low, medium, high

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: LocalizedStringResource {
        switch self {
        case .low: "Low confidence"
        case .medium: "Medium confidence"
        case .high: "High confidence"
        }
    }

    var tint: Color {
        switch self {
        case .low: .orange
        case .medium: .yellow
        case .high: .green
        }
    }

    /// How many of three bars to fill in a confidence meter.
    var level: Int {
        rawValue + 1
    }
}
