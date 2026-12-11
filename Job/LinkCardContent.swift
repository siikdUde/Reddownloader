import SwiftUI

/// The look of a post in the grid, with a highlight while the pointer is over it.
struct LinkCardContent: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @AppStorage(AppPreferences.cardEffectsKey) private var cardEffects = true
    let link: PostLink
    var localFile: URL?

    private var isInspected: Bool {
        session.inspectedLinkID == link.id
    }

    var body: some View {
        let status = session.displayStatus(for: link)

        VStack(alignment: .leading, spacing: 8) {
            PostThumbnail(link: link, localFile: localFile)
                // A light sweeps across the picture while it downloads.
                .shimmer(isActive: cardEffects && status == .working, duration: 1.2)
                .overlay(alignment: .topLeading) {
                    PostBadges(link: link)
                        .padding(8)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(link.displayTitle)
                    .font(.headline)
                    .lineLimit(2, reservesSpace: true)
                Text(link.displaySubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let labels = session.smartSearch.insight(for: link.id)?.labels, !labels.isEmpty {
                    Label(labels.prefix(3).joined(separator: " · "), systemImage: "sparkle.magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                        .accessibilityLabel("Contains \(labels.prefix(3).formatted(.list(type: .and)))")
                }
            }

            LinkStatusView(status: status)
                .font(.footnote)
                .lineLimit(1)
        }
        .padding(10)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(.tint, lineWidth: isHovering || isInspected ? 2 : 0)
        }
        .downloadingCardEffect(status, isEnabled: cardEffects)
        .scaleEffect(isHovering && !reduceMotion ? 1.02 : 1)
        .animation(Theme.animation, value: isHovering)
        .animation(Theme.animation, value: isInspected)
        .onHover { isHovering = $0 }
        .contentShape(.rect(cornerRadius: Theme.cardRadius))
        .contextMenu {
            LinkActions(link: link)
        }
        .accessibilityElement(children: .combine)
    }
}
