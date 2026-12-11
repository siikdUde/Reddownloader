import Charts
import SwiftUI

/// Where the space goes across every downloaded user and CSV, and duplicate media that can be
/// cleared out. Duplicates are moved to the Trash, never deleted outright.
struct StorageCleanupPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var report: StorageReport?
    @State private var progress: (message: String, done: Int, total: Int)?
    @State private var findsDuplicates = true
    @State private var task: Task<Void, Never>?
    @State private var chosenGroups = Set<DuplicateGroup.ID>()
    @State private var isConfirmingTrash = false
    @State private var trashMessage: String?

    var body: some View {
        Group {
            if session.outputFolder == nil {
                ContentUnavailableView("No Download Folder", systemImage: "externaldrive", description: Text("Choose where to save files first."))
            } else if let report {
                results(report)
            } else {
                VStack(spacing: 14) {
                    if let progress {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            .frame(maxWidth: 320)
                        Text(progress.message)
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "externaldrive.badge.checkmark")
                            .font(.system(size: 48))
                            .foregroundStyle(.tint)
                        Text("Measure every user’s folder in \(session.outputFolderName ?? "the download folder").")
                            .foregroundStyle(.secondary)
                        Toggle("Look for duplicate files", isOn: $findsDuplicates)
                            .fixedSize()
                        Button("Scan", systemImage: "magnifyingglass", action: scan)
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Scan Again", systemImage: "arrow.clockwise", action: scan)
                    .disabled(report == nil || progress != nil)
            }
        }
        .confirmationDialog("Move \(extrasToTrash.count) duplicate files to the Trash?", isPresented: $isConfirmingTrash) {
            Button("Move to Trash", role: .destructive, action: trashChosen)
        } message: {
            Text("One copy of each file is kept. This frees \(bytesToTrash.formatted(.byteCount(style: .file))).")
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private var chosen: [DuplicateGroup] {
        report?.duplicates.filter { chosenGroups.contains($0.id) } ?? []
    }

    private var extrasToTrash: [URL] {
        chosen.flatMap(\.extras)
    }

    private var bytesToTrash: Int64 {
        chosen.reduce(0) { $0 + $1.reclaimable }
    }

    private func results(_ report: StorageReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                MetricGrid {
                    MetricTile(title: "Total", value: report.totalBytes.formatted(.byteCount(style: .file)), detail: String(localized: "\(report.totalFiles) files"), systemImage: "externaldrive.fill")
                    MetricTile(title: "Folders", value: report.folders.count.formatted(), systemImage: "folder.fill", tint: .blue)
                    MetricTile(title: "Duplicates", value: report.duplicates.count.formatted(), detail: String(localized: "Groups of identical files"), systemImage: "doc.on.doc.fill", tint: .orange)
                    MetricTile(title: "Reclaimable", value: report.reclaimable.formatted(.byteCount(style: .file)), systemImage: "arrow.3.trianglepath", tint: .green)
                }

                foldersChart(report)
                foldersList(report)
                if !report.duplicates.isEmpty {
                    duplicatesCard(report)
                }
                if let trashMessage {
                    Label(trashMessage, systemImage: "trash.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
    }

    private func foldersChart(_ report: StorageReport) -> some View {
        let top = Array(report.folders.prefix(12))
        let rows = top.flatMap { usage in
            [
                (name: usage.name, kind: String(localized: "Images"), bytes: usage.imageBytes),
                (name: usage.name, kind: String(localized: "Videos"), bytes: usage.videoBytes),
                (name: usage.name, kind: String(localized: "Other"), bytes: usage.otherBytes)
            ]
        }
        return InsightCard(title: "Largest Folders", systemImage: "chart.bar.xaxis") {
            Chart(rows.indices, id: \.self) { index in
                let row = rows[index]
                BarMark(x: .value("Size", Double(row.bytes) / 1_048_576), y: .value("Folder", row.name))
                    .foregroundStyle(by: .value("Kind", row.kind))
            }
            .chartXAxisLabel("MB")
            .chartYScale(domain: top.map(\.name))
            .frame(height: Double(top.count) * 28 + 50)
        }
    }

    private func foldersList(_ report: StorageReport) -> some View {
        InsightCard(title: "All Folders", systemImage: "list.bullet") {
            ForEach(report.folders) { usage in
                HStack {
                    Image(systemName: usage.name == EvidencePackager.packagesFolderName ? "archivebox" : "folder")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading) {
                        Text(usage.name)
                            .lineLimit(1)
                        Text("\(usage.images) images · \(usage.videos) videos · \(usage.other) other\(usage.newest.map { " · \($0.formatted(.relative(presentation: .named)))" } ?? "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(usage.bytes.formatted(.byteCount(style: .file)))
                        .monospacedDigit()
                    Button(FileRevealer.actionTitle, systemImage: "folder") {
                        FileRevealer.reveal([usage.folder])
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func duplicatesCard(_ report: StorageReport) -> some View {
        InsightCard(title: "Duplicate Files", systemImage: "doc.on.doc") {
            HStack {
                Button(chosenGroups.count == report.duplicates.count ? "Select None" : "Select All") {
                    chosenGroups = chosenGroups.count == report.duplicates.count ? [] : Set(report.duplicates.map(\.id))
                }
                Spacer()
                Button("Move \(extrasToTrash.count) Extras to Trash", systemImage: "trash", role: .destructive) {
                    isConfirmingTrash = true
                }
                .disabled(extrasToTrash.isEmpty)
            }
            ForEach(report.duplicates.prefix(150)) { group in
                HStack(alignment: .top, spacing: 12) {
                    Toggle("Select", isOn: Binding(
                        get: { chosenGroups.contains(group.id) },
                        set: { isOn in
                            if isOn { chosenGroups.insert(group.id) } else { chosenGroups.remove(group.id) }
                        }
                    ))
                    .labelsHidden()
                    LocalThumbnail(file: group.keep, maxPixelSize: 160)
                        .frame(width: 56, height: 56)
                        .clipShape(.rect(cornerRadius: 8))
                        .onTapGesture {
                            session.preview(group.keep, among: group.files)
                        }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(group.files.count) copies · \(group.bytes.formatted(.byteCount(style: .file))) each")
                            .bold()
                        ForEach(group.files, id: \.self) { file in
                            HStack(spacing: 4) {
                                Image(systemName: file == group.keep ? "checkmark.circle.fill" : "minus.circle")
                                    .foregroundStyle(file == group.keep ? .green : .secondary)
                                Text(relativePath(file, in: report.root))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
    }

    private func relativePath(_ file: URL, in root: URL) -> String {
        let base = root.standardizedFileURL.path(percentEncoded: false)
        let path = file.standardizedFileURL.path(percentEncoded: false)
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)).trimmingPrefix("/").description : file.lastPathComponent
    }

    private func scan() {
        guard let root = session.outputFolder else { return }
        let findsDuplicates = findsDuplicates
        report = nil
        chosenGroups = []
        trashMessage = nil
        progress = (String(localized: "Starting"), 0, 1)
        task = Task {
            do {
                let result = try await StorageScanner.scan(root, findsDuplicates: findsDuplicates) { message, done, total in
                    await MainActor.run {
                        progress = (message, done, total)
                    }
                }
                withAnimation(Theme.animation) {
                    report = result
                }
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }

    private func trashChosen() {
        let files = extrasToTrash
        let failed = StorageScanner.trash(files)
        trashMessage = String(localized: "Moved \(files.count - failed.count) files to the Trash")
        if !failed.isEmpty {
            session.errorMessage = String(localized: "\(failed.count) files couldn’t be moved to the Trash.")
        }
        scan()
    }
}
