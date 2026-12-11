import SwiftUI

/// One file in the gallery's filmstrip; the shown file is outlined and lifted.
struct GalleryThumbnail: View {
    let file: URL
    let isVideo: Bool
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
                .frame(width: 96, height: 72)
                .overlay {
                    LocalThumbnail(file: file, maxPixelSize: 220)
                }
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.tint, lineWidth: isSelected ? 3 : 0)
                }
                .scaleEffect(isSelected ? 1.06 : 1)
                .opacity(isSelected ? 1 : 0.75)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: isSelected)
        .accessibilityLabel(file.lastPathComponent)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
