import SwiftUI

/// A post's image, or a symbol for its kind when no still image is known.
struct PostThumbnail: View {
    let link: PostLink
    /// A downloaded file for the post, shown instead of Reddit's thumbnail when there is one.
    var localFile: URL?

    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let localFile {
                    LocalThumbnail(file: localFile, maxPixelSize: 480)
                } else if let url = link.thumbnailURL {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else if phase.error != nil {
                            placeholder
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipShape(.rect(cornerRadius: Theme.cardRadius - 6))
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: placeholderSymbol)
            .font(.largeTitle)
            .foregroundStyle(.tertiary)
    }

    private var placeholderSymbol: String {
        if link.redditPost?.isVideo ?? MediaHost.isVideo(link.url) {
            return "play.rectangle"
        }
        if link.redditPost?.kind == .comment {
            return "text.bubble"
        }
        if link.url.path().contains("/gallery/") || (link.redditPost?.archivedMediaURLs.count ?? 0) > 1 {
            return "photo.stack"
        }
        return "photo"
    }
}
