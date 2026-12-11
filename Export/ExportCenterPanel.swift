import SwiftUI

/// Exports the open job as an offline HTML gallery, a CSV spreadsheet, and a JSON dataset,
/// written into the job's folder beside the media.
struct ExportCenterPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var exportsHTML = true
    @State private var exportsCSV = true
    @State private var exportsJSON = true
    @State private var isExporting = false
    @State private var written: [URL] = []
    @State private var exportCount = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                Text("Exports go into \(session.jobFolder?.lastPathComponent ?? "the job’s folder"), next to the downloaded files, so the gallery’s pictures load without an internet connection.")
                    .foregroundStyle(.secondary)

                ForEach(DatasetExporter.Format.allCases) { format in
                    formatCard(format)
                }

                HStack {
                    Button(isExporting ? "Exporting…" : "Export", systemImage: "square.and.arrow.up", action: export)
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(formats.isEmpty || isExporting)
                        .symbolEffect(.bounce, value: exportCount)
                    if isExporting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Text("Video and Report")
                    .font(.title3)
                    .bold()
                    .padding(.top, 8)
                MediaExportsSection()

                if !written.isEmpty {
                    InsightCard(title: "Exported", systemImage: "checkmark.circle") {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(written, id: \.self) { file in
                                HStack {
                                    Label(file.lastPathComponent, systemImage: "doc")
                                    Spacer()
                                    Button("Open", systemImage: "arrow.up.forward.square") {
                                        openURL(file)
                                    }
                                    Button(FileRevealer.actionTitle, systemImage: "folder") {
                                        FileRevealer.reveal([file])
                                    }
                                    .labelStyle(.iconOnly)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
            .animation(Theme.animation, value: written)
        }
    }

    private var formats: Set<DatasetExporter.Format> {
        var formats = Set<DatasetExporter.Format>()
        if exportsHTML { formats.insert(.html) }
        if exportsCSV { formats.insert(.csv) }
        if exportsJSON { formats.insert(.json) }
        return formats
    }

    private func isOn(_ format: DatasetExporter.Format) -> Binding<Bool> {
        switch format {
        case .html: $exportsHTML
        case .csv: $exportsCSV
        case .json: $exportsJSON
        }
    }

    private func formatCard(_ format: DatasetExporter.Format) -> some View {
        Toggle(isOn: isOn(format)) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(format.title)
                        .bold()
                    Text(format.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: format.systemImage)
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 36)
            }
        }
        .toggleStyle(.switch)
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private func export() {
        guard let folder = session.jobFolder else { return }
        let items = ExportItem.items(from: session)
        let title = session.jobTitle
        let formats = formats
        isExporting = true
        Task {
            do {
                written = try await DatasetExporter.export(items, formats: formats, title: title, to: folder)
                exportCount += 1
            } catch {
                session.errorMessage = error.localizedDescription
            }
            isExporting = false
        }
    }
}
