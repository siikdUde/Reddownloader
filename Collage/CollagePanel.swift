import SwiftUI
import UniformTypeIdentifiers

/// Arranges chosen pictures into a grid, mosaic, filmstrip, or captioned storyboard and saves it
/// as an image or a multi-page PDF.
struct CollagePanel: View {
    @Environment(DownloadSession.self) private var session

    private struct Choice: Identifiable, Hashable {
        let file: URL
        let title: String
        let date: Date?
        let subreddit: String
        var id: URL { file }
    }

    @State private var available: [Choice] = []
    @State private var chosen: [Choice] = []
    @State private var settings = CollageSettings()
    @State private var preview: CGImage?
    @State private var isRendering = false
    @State private var saved: URL?

    var body: some View {
        HStack(spacing: 0) {
            picker
                .frame(width: 260)
            Divider()
            VStack(spacing: 0) {
                settingsBar
                Divider()
                ZStack {
                    Color.black.opacity(0.85)
                    if let preview {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .padding()
                    } else {
                        ContentUnavailableView("Choose Pictures", systemImage: "rectangle.3.group", description: Text("Click pictures on the left to add them. Drag the list to change the order."))
                    }
                    if isRendering {
                        ProgressView()
                    }
                }
                orderList
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Save", systemImage: "square.and.arrow.down") {
                    Button("PNG Image") { save(.png) }
                    Button("JPEG Image") { save(.jpeg) }
                    Button("PDF Storyboard") { savePDF() }
                }
                .disabled(chosen.isEmpty)
            }
        }
        .task {
            available = ExportItem.items(from: session).flatMap { item in
                item.files.filter { ["jpg", "jpeg", "png", "webp", "heic", "gif"].contains($0.pathExtension.lowercased()) }
                    .map { Choice(file: $0, title: item.title, date: item.created, subreddit: item.subreddit) }
            }
        }
        .task(id: RenderKey(files: chosen.map(\.file), settings: settings)) {
            await renderPreview()
        }
    }

    private struct RenderKey: Hashable {
        let files: [URL]
        let settings: CollageSettings
    }

    // MARK: - Pieces

    private var picker: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 6) {
                ForEach(available) { choice in
                    let index = chosen.firstIndex(of: choice)
                    Button {
                        if let index { chosen.remove(at: index) } else { chosen.append(choice) }
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { LocalThumbnail(file: choice.file, maxPixelSize: 160) }
                            .clipShape(.rect(cornerRadius: 6))
                            .overlay(alignment: .topTrailing) {
                                if let index {
                                    Text(index + 1, format: .number)
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(5)
                                        .background(.tint, in: .circle)
                                        .padding(3)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(.tint, lineWidth: index == nil ? 0 : 3)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.title)
                    .accessibilityAddTraits(index == nil ? [] : .isSelected)
                }
            }
            .padding(8)
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Text("\(chosen.count) chosen")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    chosen = []
                }
                .disabled(chosen.isEmpty)
            }
            .padding(8)
            .background(.bar)
        }
    }

    private var settingsBar: some View {
        HStack(spacing: 14) {
            Picker("Layout", selection: $settings.layout) {
                ForEach(CollageLayout.allCases) { layout in
                    Label(String(localized: layout.title), systemImage: layout.systemImage).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Picker("Background", selection: $settings.background) {
                ForEach(CollageBackground.allCases) { background in
                    Text(background.title).tag(background)
                }
            }
            .fixedSize()
            LabeledContent("Spacing") {
                Slider(value: $settings.spacing, in: 0...40, step: 2)
                    .frame(width: 90)
            }
            LabeledContent("Corners") {
                Slider(value: $settings.cornerRadius, in: 0...40, step: 2)
                    .frame(width: 90)
            }
            if settings.layout == .storyboard {
                Toggle("Captions", isOn: $settings.showsCaptions)
            }
            Picker("Width", selection: $settings.width) {
                Text("1600 px").tag(1600)
                Text("2400 px").tag(2400)
                Text("3600 px").tag(3600)
            }
            .fixedSize()
        }
        .padding(10)
    }

    private var orderList: some View {
        List {
            ForEach(chosen) { choice in
                HStack {
                    LocalThumbnail(file: choice.file, maxPixelSize: 80)
                        .frame(width: 32, height: 32)
                        .clipShape(.rect(cornerRadius: 4))
                    Text(choice.title)
                        .lineLimit(1)
                    Spacer()
                    Button("Remove", systemImage: "xmark.circle.fill") {
                        chosen.removeAll { $0 == choice }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            .onMove { from, to in
                chosen.move(fromOffsets: from, toOffset: to)
            }
            if let saved {
                Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .listStyle(.plain)
        .frame(height: chosen.isEmpty && saved == nil ? 0 : 150)
    }

    // MARK: - Rendering

    private func items(maxPixelSize: Int) async -> [CollageItem] {
        let choices = chosen
        return await Task.detached {
            choices.compactMap { choice in
                LocalImageLoader.still(at: choice.file, maxPixelSize: maxPixelSize).map { image in
                    CollageItem(
                        image: image,
                        title: choice.title,
                        detail: [choice.date?.formatted(date: .abbreviated, time: .omitted), choice.subreddit.isEmpty ? nil : "r/\(choice.subreddit)"]
                            .compactMap(\.self).joined(separator: " · ")
                    )
                }
            }
        }.value
    }

    private func renderPreview() async {
        guard !chosen.isEmpty else {
            preview = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        isRendering = true
        let loaded = await items(maxPixelSize: 700)
        var previewSettings = settings
        // The preview is drawn smaller, with spacing scaled to match.
        let scale = 1200 / Double(settings.width)
        previewSettings.width = 1200
        previewSettings.spacing = settings.spacing * scale
        previewSettings.cornerRadius = settings.cornerRadius * scale
        let rendered = await Task.detached { CollageRenderer.render(loaded, settings: previewSettings) }.value
        guard !Task.isCancelled else { return }
        preview = rendered
        isRendering = false
    }

    private var baseName: String {
        "\(FolderNaming.sanitize(session.jobTitle)) \(String(localized: settings.layout.title)) \(Date.now.formatted(.iso8601.year().month().day()))"
    }

    private func save(_ type: UTType) {
        guard let folder = session.jobFolder?.appending(path: "Collages", directoryHint: .isDirectory) else { return }
        let settings = settings
        let file = folder.appending(path: "\(baseName).\(type == .png ? "png" : "jpg")")
        isRendering = true
        Task {
            let loaded = await items(maxPixelSize: max(settings.width / 2, 1200))
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                guard let image = await Task.detached(operation: { CollageRenderer.render(loaded, settings: settings) }).value else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try CollageRenderer.write(image, as: type, to: file)
                saved = file
                FileRevealer.reveal([file])
            } catch {
                session.errorMessage = error.localizedDescription
            }
            isRendering = false
        }
    }

    private func savePDF() {
        guard let folder = session.jobFolder?.appending(path: "Collages", directoryHint: .isDirectory) else { return }
        let settings = settings
        let title = session.jobTitle
        let file = folder.appending(path: "\(baseName).pdf")
        isRendering = true
        Task {
            let loaded = await items(maxPixelSize: 1000)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await CollageRenderer.writePDF(loaded, settings: settings, title: title, to: file)
                saved = file
                FileRevealer.reveal([file])
            } catch {
                session.errorMessage = error.localizedDescription
            }
            isRendering = false
        }
    }
}
