import SwiftUI

/// One group of look-alike images: the copy that would be kept, then the extras, with buttons
/// to preview, show in Finder, or trash the extras.
struct SimilarClusterView: View {
    let cluster: SimilarCluster
    let trashExtras: () -> Void

    @Environment(DownloadSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("\(cluster.images.count) copies", systemImage: "square.on.square")
                    .font(.headline)
                Text("· \(cluster.wastedBytes.formatted(.byteCount(style: .file))) in extras")
                    .foregroundStyle(.secondary)
                Spacer()
                Button(FileRevealer.actionTitle, systemImage: "folder") {
                    FileRevealer.reveal(cluster.images.map(\.file))
                }
                Button("Trash Extras", systemImage: "trash", role: .destructive, action: trashExtras)
            }
            .buttonStyle(.borderless)

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(cluster.images, id: \.file) { image in
                        thumbnail(image, isKeeper: image.file == cluster.keeper.file)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private func thumbnail(_ image: ImageFingerprint, isKeeper: Bool) -> some View {
        Button {
            session.preview(image.file, among: cluster.images.map(\.file))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                LocalThumbnail(file: image.file, maxPixelSize: 320)
                    .frame(width: 140, height: 110)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(alignment: .topLeading) {
                        if isKeeper {
                            Label("Keep", systemImage: "star.fill")
                                .font(.caption)
                                .bold()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .glassEffect(.regular.tint(.green.opacity(0.4)), in: .capsule)
                                .padding(6)
                        }
                    }
                Text(image.bytes.formatted(.byteCount(style: .file)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !isKeeper {
                    Text("\(image.distance(to: cluster.keeper)) bits different")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        .help(image.file.lastPathComponent)
        .accessibilityLabel(image.file.lastPathComponent)
    }
}
