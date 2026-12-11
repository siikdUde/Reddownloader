import SwiftUI

/// One post in the Change Monitor: its title, community, date, and what happened to it.
struct ChangeRow: View {
    let post: ProfileSnapshot.Post
    let detail: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(post.title.isEmpty ? String(localized: "Untitled") : post.title)
                    .lineLimit(2)
                Text("r/\(post.subreddit) · \(post.created.map(IntelFormat.day) ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(detail)
                .font(.callout)
                .foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
    }
}
