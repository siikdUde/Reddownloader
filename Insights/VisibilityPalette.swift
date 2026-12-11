import SwiftUI

/// The same colors the visibility badges use, so charts read like the rest of the app.
enum VisibilityPalette {
    static let names: [String] = [
        String(localized: PostVisibility.visible.title),
        String(localized: PostVisibility.hidden.title),
        String(localized: PostVisibility.removed.title),
        String(localized: PostVisibility.deleted.title),
        String(localized: "Comment")
    ]

    static let colors: [Color] = [.green, .purple, .orange, .red, .blue]

    static func color(for visibility: PostVisibility) -> Color {
        switch visibility {
        case .visible: colors[0]
        case .hidden: colors[1]
        case .removed: colors[2]
        case .deleted: colors[3]
        }
    }
}
