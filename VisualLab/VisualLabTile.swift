import SwiftUI

/// One image in the Visual Lab grid, with its palette along the bottom and, when finding
/// look-alikes, how similar it is.
struct VisualLabTile: View {
    let record: VisualRecord
    let distance: Double?
    let isSelected: Bool
    let isAnchor: Bool
    let select: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: select) {
            LocalThumbnail(file: record.file, maxPixelSize: 360)
                .aspectRatio(1, contentMode: .fill)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 0) {
                        ForEach(record.palette, id: \.self) { color in
                            color.color
                                .frame(maxWidth: .infinity)
                                .layoutPriority(color.weight)
                        }
                    }
                    .frame(height: 8)
                }
                .overlay(alignment: .topTrailing) {
                    if let distance, !isAnchor {
                        Text(similarity(distance))
                            .font(.caption)
                            .bold()
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .glassEffect(.regular, in: .capsule)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 4) {
                        if isAnchor {
                            Image(systemName: "scope")
                        }
                        if record.faceCount > 0 {
                            Label("\(record.faceCount)", systemImage: "person.fill")
                        }
                    }
                    .font(.caption)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .glassEffect(.regular, in: .capsule)
                    .padding(6)
                    .opacity(isAnchor || record.faceCount > 0 ? 1 : 0)
                }
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isAnchor ? Color.orange : Color.accentColor, lineWidth: isSelected || isAnchor ? 3 : 0)
                }
                .scaleEffect(isHovering ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: isHovering)
        .accessibilityLabel(Text(record.labels.first ?? record.file.lastPathComponent))
        .accessibilityValue(distance.map { Text("\(similarity($0)) similar") } ?? Text(""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Feature-print distances run from 0 (identical) to roughly 1 or more; shown as a percentage.
    private func similarity(_ distance: Double) -> String {
        IntelFormat.percent(max(0, 1 - distance))
    }
}
