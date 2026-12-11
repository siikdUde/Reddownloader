import SwiftUI

/// A followed user in Watchtower: when they were last checked, with a pulse while being checked.
struct WatchedUserRow: View {
    let user: FollowedUser
    let lastChecked: Date?
    let isChecking: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            Image(systemName: isChecking ? "dot.radiowaves.left.and.right" : "person.crop.circle")
                .foregroundStyle(isChecking ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isChecking && !reduceMotion)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
                Text("u/\(user.username)")
                Group {
                    if let lastChecked {
                        Text("Checked \(lastChecked, format: .relative(presentation: .named))")
                    } else {
                        Text("Not checked yet")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
