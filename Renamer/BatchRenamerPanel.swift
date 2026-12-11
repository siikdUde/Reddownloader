import SwiftUI

/// Gives the job's files readable names from a template, such as
/// `2024-05-17 pics - Sunset at the pier (1).jpg`, optionally sorted into subfolders. The
/// renamed set is written to its own folder so the originals, which the app relies on, stay put.
struct BatchRenamerPanel: View {
    @Environment(DownloadSession.self) private var session

    @AppStorage("renameTemplate") private var pattern = RenameTemplate.presets[0].pattern
    @State private var mode = RenameMode.hardLink
    @State private var folderName = "Renamed"
    @State private var items: [ExportItem] = []
    @State private var steps: [RenameStep] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var result: RenamePlanner.Result?
    @State private var task: Task<Void, Never>?

    private var user: String {
        session.profile?.username ?? session.jobFolder?.lastPathComponent ?? "files"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                InsightCard(title: "Name Template", systemImage: "character.cursor.ibeam") {
                    HStack {
                        TextField("Template", text: $pattern)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                        Menu("Presets") {
                            ForEach(RenameTemplate.presets, id: \.pattern) { preset in
                                Button {
                                    pattern = preset.pattern
                                } label: {
                                    Text(preset.name)
                                    Text(preset.pattern)
                                }
                            }
                        }
                        .fixedSize()
                    }
                    FlowLayout(spacing: 6) {
                        ForEach(RenameTemplate.tokens) { token in
                            Button(token.name) {
                                pattern += pattern.hasSuffix(" ") || pattern.hasSuffix("/") || pattern.isEmpty ? token.name : " " + token.name
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .font(.caption.monospaced())
                            .help(Text(token.meaning))
                        }
                    }
                    Text("Click a token to add it. Use / to make subfolders.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                InsightCard(title: "Output", systemImage: "folder") {
                    LabeledContent("Folder") {
                        TextField("Folder", text: $folderName)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 240)
                    }
                    Picker("Write as", selection: $mode) {
                        ForEach(RenameMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Links take no extra space and point at the same data as the originals. Copies are independent files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                InsightCard(title: "Preview (\(steps.count) files)", systemImage: "eye") {
                    if steps.isEmpty {
                        Text("No downloaded files yet.")
                            .foregroundStyle(.secondary)
                    }
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        ForEach(steps.prefix(40)) { step in
                            GridRow {
                                Text(step.source.lastPathComponent)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Image(systemName: "arrow.right")
                                    .foregroundStyle(.tertiary)
                                Text(step.destination)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .font(.callout)
                        }
                    }
                    if steps.count > 40 {
                        Text("…and \(steps.count - 40) more")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 12) {
                    if progress == nil {
                        Button("Rename \(steps.count) Files", systemImage: "pencil.and.list.clipboard", action: apply)
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                            .disabled(steps.isEmpty || folderName.trimmingCharacters(in: .whitespaces).isEmpty)
                    } else {
                        Button("Stop", systemImage: "stop.fill") {
                            task?.cancel()
                        }
                    }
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
                        Text("\(result.written) files written\(result.failed.isEmpty ? "" : ", \(result.failed.count) failed"). A rename-map.csv lists every old and new name.")
                    } icon: {
                        Image(systemName: result.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.failed.isEmpty ? .green : .orange)
                    }
                    Button("Show Folder", systemImage: "folder") {
                        FileRevealer.reveal([result.folder])
                    }
                }
            }
            .padding()
        }
        .task {
            items = ExportItem.items(from: session).filter { !$0.files.isEmpty }
            replan()
        }
        .onChange(of: pattern) {
            replan()
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private func replan() {
        result = nil
        steps = RenamePlanner.plan(items, template: RenameTemplate(pattern: pattern), user: user)
    }

    private func apply() {
        let name = folderName.replacing("/", with: "-").trimmingCharacters(in: .whitespaces)
        guard let folder = session.jobFolder?.appending(path: name, directoryHint: .isDirectory) else { return }
        let steps = steps
        let mode = mode
        progress = (0, steps.count)
        task = Task {
            do {
                result = try await RenamePlanner.apply(steps, mode: mode, into: folder) { done, total in
                    await MainActor.run {
                        progress = (done, total)
                    }
                }
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }
}
