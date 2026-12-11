import SwiftUI

/// One media link found for a post, with what kind of media it is and buttons to open or copy it.
struct MediaLinkRow: View {
    let url: URL

    @Environment(\.openURL) private var openURL

    private var host: String {
        let host = url.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private var symbol: String {
        if MediaHost.redgifsID(from: url) != nil || MediaHost.isVideo(url) {
            return "play.rectangle"
        }
        if MediaHost.imgurAlbumID(from: url) != nil {
            return "photo.stack"
        }
        return "photo"
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(host)
                    .font(.callout.weight(.medium))
                Text(url.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Button("Open", systemImage: "arrow.up.forward.square") {
                openURL(url)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            Button("Copy", systemImage: "doc.on.doc") {
                Pasteboard.copy(url.absoluteString)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .help(url.absoluteString)
    }
}
