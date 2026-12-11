import SwiftUI

/// The files saved for a post, as a scrolling row of thumbnails. Choosing one opens Quick Look.
struct SavedFilesStrip: View {
    let files: [URL]
    let open: (URL) -> Void

    private static let size = 72.0

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(files, id: \.self) { file in
                    Button {
                        open(file)
                    } label: {
                        thumbnail(for: file)
                    }
                    .buttonStyle(.plain)
                    .help(file.lastPathComponent)
                    .accessibilityLabel(file.lastPathComponent)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func thumbnail(for file: URL) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.quaternary)
            .frame(width: Self.size, height: Self.size)
            .overlay {
                LocalThumbnail(file: file, maxPixelSize: 200)
            }
            .clipShape(.rect(cornerRadius: 8))
    }
}
