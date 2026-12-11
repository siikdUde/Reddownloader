import Charts
import SwiftUI

/// Arranges the job's downloads into folders by community, year, month, status, or kind. Files
/// are hard-linked, so the organized view takes no extra space and the originals stay put.
struct OrganizerPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var grouping = OrganizeGrouping.community
    @State private var items: [ExportItem] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var result: FileOrganizer.Result?

    var body: some View {
        let preview = FileOrganizer.preview(items, grouping: grouping)

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                Picker("Arrange by", selection: $grouping) {
                    ForEach(OrganizeGrouping.allCases) { grouping in
                        Text(grouping.title).tag(grouping)
                    }
                }
                .pickerStyle(.segmented)

                Text("Creates “\(grouping.folderName)” inside \(session.jobFolder?.lastPathComponent ?? "the job’s folder") with a folder for each \(String(localized: grouping.title).lowercased()). Files are hard-linked: they take no extra space, and the originals aren’t moved or changed.")
                    .foregroundStyle(.secondary)

                InsightCard(title: "Preview: \(preview.count) folders", systemImage: "folder.badge.gearshape") {
                    if preview.isEmpty {
                        Text("No downloaded files yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(preview.prefix(16), id: \.group) { group in
                            BarMark(x: .value("Files", group.files), y: .value("Folder", group.group))
                                .foregroundStyle(Color.accentColor.gradient)
                                .annotation(position: .trailing) {
                                    Text(group.files, format: .number)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                        }
                        .chartXAxis(.hidden)
                        .frame(height: Double(min(preview.count, 16)) * 26 + 10)
                        .animation(Theme.animation, value: grouping)
                        if preview.count > 16 {
                            Text("…and \(preview.count - 16) more folders")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button("Organize", systemImage: "wand.and.stars", action: organize)
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(preview.isEmpty || progress != nil)
                    if let progress {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            .frame(maxWidth: 240)
                        Text("\(progress.done) of \(progress.total)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                if let result {
                    Label {
                        Text("Done: \(result.linked) linked, \(result.copied) copied, \(result.skipped) already there.")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .symbolEffect(.bounce, value: result.linked)
                    }
                    Button("Show Organized Folder", systemImage: "folder") {
                        FileRevealer.reveal([result.folder])
                    }
                }
            }
            .padding()
            .animation(Theme.animation, value: result != nil)
        }
        .task {
            items = ExportItem.items(from: session)
        }
        .onChange(of: grouping) {
            result = nil
        }
    }

    private func organize() {
        guard let folder = session.jobFolder else { return }
        let items = items
        let grouping = grouping
        progress = (0, 1)
        result = nil
        Task {
            do {
                result = try await FileOrganizer.organize(items, grouping: grouping, in: folder) { done, total in
                    await MainActor.run {
                        progress = (done, total)
                    }
                }
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }
}
