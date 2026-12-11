import SwiftUI

/// Everything known about the chosen image: a large preview, its palette with hex values, what's
/// in it, faces, size, and a button to find look-alikes.
struct VisualDetailSidebar: View {
    let record: VisualRecord
    let isAnchor: Bool
    let toggleLookAlikes: () -> Void

    @Environment(DownloadSession.self) private var session

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LocalThumbnail(file: record.file, maxPixelSize: 900, contentMode: .fit)
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .clipShape(.rect(cornerRadius: 12))

                Button(isAnchor ? "Stop Finding Look-Alikes" : "Find Look-Alikes", systemImage: isAnchor ? "xmark.circle" : "scope", action: toggleLookAlikes)
                    .buttonStyle(.glassProminent)
                    .frame(maxWidth: .infinity)

                InspectorSection(title: "Palette", systemImage: "paintpalette") {
                    ForEach(record.palette, id: \.self) { color in
                        HStack {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(color.color)
                                .frame(width: 28, height: 18)
                            Text(color.hex)
                                .monospaced()
                                .textSelection(.enabled)
                            Spacer()
                            Text(IntelFormat.percent(color.weight))
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }

                if !record.labels.isEmpty {
                    InspectorSection(title: "In the Picture", systemImage: "sparkle.magnifyingglass") {
                        FlowLayout(spacing: 6) {
                            ForEach(record.labels, id: \.self) { label in
                                Text(label)
                                    .font(.callout)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.tint.opacity(0.15), in: .capsule)
                            }
                        }
                    }
                }

                InspectorSection(title: "Details", systemImage: "info.circle") {
                    InspectorRow(title: "Size", value: "\(record.width) × \(record.height)")
                    InspectorRow(title: "Faces", value: record.faceCount.formatted())
                    InspectorRow(title: "Colorfulness", value: IntelFormat.percent(record.colorfulness))
                    InspectorRow(title: "Brightness", value: IntelFormat.percent(record.brightness))
                    InspectorRow(title: "File", value: record.file.lastPathComponent, copyable: true)
                }

                HStack {
                    Button("Quick Look", systemImage: "eye") {
                        session.preview(record.file, among: [record.file])
                    }
                    Button(FileRevealer.actionTitle, systemImage: "folder") {
                        FileRevealer.reveal([record.file])
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .id(record.id)
            .transition(.opacity)
        }
    }
}
