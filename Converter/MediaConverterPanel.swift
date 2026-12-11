import SwiftUI

/// Batch-converts the job's saved images to JPEG, HEIC, or PNG, optionally shrinking them and
/// stripping location and camera data, so they're ready to share or archive.
struct MediaConverterPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var settings = ConversionSettings()
    @State private var files: [URL] = []
    @State private var totalBytes: Int64 = 0
    @State private var progress: (done: Int, total: Int)?
    @State private var result: MediaConverter.Result?
    @State private var task: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                Text("Makes converted copies of the \(files.count) images saved for this job (\(totalBytes.formatted(.byteCount(style: .file)))) in “\(settings.folderName)” inside \(session.jobFolder?.lastPathComponent ?? "the job’s folder"). The originals aren’t changed.")
                    .foregroundStyle(.secondary)

                InsightCard(title: "Format", systemImage: "photo.badge.arrow.down") {
                    Picker("Format", selection: $settings.format) {
                        ForEach(ConversionFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(settings.format.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    if settings.format.isLossy {
                        LabeledContent {
                            Slider(value: $settings.quality, in: 0.4...1, step: 0.05)
                                .frame(maxWidth: 320)
                        } label: {
                            Text("Quality \(settings.quality, format: .percent.precision(.fractionLength(0)))")
                                .monospacedDigit()
                        }
                    }
                }

                InsightCard(title: "Size", systemImage: "arrow.down.right.and.arrow.up.left") {
                    Picker("Longest side", selection: $settings.maxDimension) {
                        ForEach(ConversionSettings.sizeChoices, id: \.self) { size in
                            if let size {
                                Text("\(size) px").tag(size as Int?)
                            } else {
                                Text("Original").tag(size)
                            }
                        }
                    }
                    Text("Smaller images are never enlarged.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                InsightCard(title: "Privacy", systemImage: "hand.raised") {
                    Toggle("Strip metadata", isOn: $settings.stripsMetadata)
                    Text("Removes GPS location, camera, dates, and editing history from the copies.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Toggle("Include animated images", isOn: $settings.includesAnimated)
                    Text("Animated GIFs and WebPs keep only their first frame when converted.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    if progress == nil {
                        Button("Convert \(files.count) Images", systemImage: "wand.and.stars", action: convert)
                            .buttonStyle(.glassProminent)
                            .controlSize(.large)
                            .disabled(files.isEmpty)
                    } else {
                        Button("Stop", systemImage: "stop.fill") {
                            task?.cancel()
                        }
                        .controlSize(.large)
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
                    resultCard(result)
                }
            }
            .padding()
            .animation(Theme.animation, value: result?.converted)
            .animation(Theme.animation, value: settings.format)
        }
        .task {
            await loadFiles()
        }
        .onChange(of: settings) {
            result = nil
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private func resultCard(_ result: MediaConverter.Result) -> some View {
        InsightCard(title: "Converted", systemImage: "checkmark.circle") {
            Label {
                Text("\(result.converted) converted, \(result.skipped) skipped, \(result.failed.count) failed.")
            } icon: {
                Image(systemName: result.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(result.failed.isEmpty ? .green : .orange)
                    .symbolEffect(.bounce, value: result.converted)
            }
            if result.bytesBefore > 0 {
                HStack(spacing: 8) {
                    Text(result.bytesBefore.formatted(.byteCount(style: .file)))
                    Image(systemName: "arrow.right")
                    Text(result.bytesAfter.formatted(.byteCount(style: .file)))
                        .bold()
                    Text(result.savings >= 0 ? "\(result.savings, format: .percent.precision(.fractionLength(0))) smaller" : "\(-result.savings, format: .percent.precision(.fractionLength(0))) larger")
                        .foregroundStyle(result.savings >= 0 ? .green : .orange)
                }
                .monospacedDigit()
            }
            if !result.failed.isEmpty {
                DisclosureGroup("Failed files") {
                    ForEach(result.failed, id: \.self) { file in
                        Text(file.lastPathComponent)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button("Show Converted Folder", systemImage: "folder") {
                FileRevealer.reveal([result.folder])
            }
        }
    }

    private func loadFiles() async {
        let items = ExportItem.items(from: session)
        let found = MediaConverter.convertible(items.flatMap(\.files))
        files = found
        totalBytes = await Self.totalSize(of: found)
    }

    @concurrent
    private static func totalSize(of files: [URL]) async -> Int64 {
        files.reduce(0) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    private func convert() {
        guard let folder = session.jobFolder else { return }
        let files = files
        let settings = settings
        result = nil
        progress = (0, files.count)
        task = Task {
            do {
                result = try await MediaConverter.convert(files, settings: settings, in: folder) { done, total in
                    await MainActor.run {
                        progress = (done, total)
                    }
                }
            } catch is CancellationError {
                // Stopped by the user; whatever was written stays.
            } catch {
                session.errorMessage = error.localizedDescription
            }
            progress = nil
        }
    }
}
