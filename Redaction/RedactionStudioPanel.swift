import SwiftUI

/// Hides faces, text, and anything else in saved images before they're shared. Faces and text
/// are found automatically; drag across the image to cover anything else. Copies are saved
/// without the original's metadata, and the originals are never changed.
struct RedactionStudioPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var files: [URL] = []
    @State private var selected: URL?
    @State private var image: CGImage?
    @State private var preview: CGImage?
    @State private var regionsByFile: [URL: [RedactionRegion]] = [:]
    @State private var style = RedactionStyle.pixelate
    @State private var strength = 1.0
    @State private var draft: CGRect?
    @State private var focusedRegion: RedactionRegion.ID?
    @State private var isDetecting = false
    @State private var batchProgress: (done: Int, total: Int)?
    @State private var batchTask: Task<Void, Never>?
    @State private var message: String?

    private var regions: [RedactionRegion] {
        selected.flatMap { regionsByFile[$0] } ?? []
    }

    private var outputFolder: URL? {
        session.jobFolder?.appending(path: "Redacted", directoryHint: .isDirectory)
    }

    var body: some View {
        VStack(spacing: 0) {
            if files.isEmpty {
                ContentUnavailableView("No Images", systemImage: "photo", description: Text("Downloaded images for this job appear here."))
            } else {
                strip
                Divider()
                HStack(spacing: 0) {
                    canvas
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black)
                    Divider()
                    controls
                        .frame(width: 280)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save Redacted Copy", systemImage: "square.and.arrow.down", action: saveCurrent)
                    .buttonStyle(.glassProminent)
                    .disabled(regions.isEmpty || preview == nil)
            }
        }
        .task {
            files = ExportItem.items(from: session).flatMap(\.files).filter { ["jpg", "jpeg", "png", "webp", "heic"].contains($0.pathExtension.lowercased()) }
            selected = files.first
        }
        .task(id: selected) {
            guard let selected else { return }
            focusedRegion = nil
            image = nil
            preview = nil
            let loaded = await Task.detached { Redactor.load(selected) }.value
            guard !Task.isCancelled else { return }
            image = loaded
        }
        .task(id: PreviewKey(image: image.map(ObjectIdentifier.init), regions: regions, style: style, strength: strength)) {
            guard let image else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let rendered = await Redactor.render(image, regions: regions, style: style, strength: strength)
            guard !Task.isCancelled else { return }
            preview = rendered
        }
        .onDisappear {
            batchTask?.cancel()
        }
    }

    private struct PreviewKey: Hashable {
        let image: ObjectIdentifier?
        let regions: [RedactionRegion]
        let style: RedactionStyle
        let strength: Double
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(files, id: \.self) { file in
                    GalleryThumbnail(file: file, isVideo: false, isSelected: file == selected) {
                        selected = file
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let count = regionsByFile[file]?.count, count > 0 {
                            Text(count, format: .number)
                                .font(.caption2.bold())
                                .padding(4)
                                .background(.red, in: .circle)
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            .padding(10)
        }
        .scrollIndicators(.hidden)
        .frame(height: 92)
    }

    // MARK: - Canvas

    private var canvas: some View {
        GeometryReader { geometry in
            let frame = fittedRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                if let shown = preview ?? image {
                    Image(decorative: shown, scale: 1)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
                ForEach(regions) { region in
                    let rect = denormalized(region.rect, in: frame)
                    Rectangle()
                        .strokeBorder(focusedRegion == region.id ? Color.yellow : color(for: region.source), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .contentShape(.rect)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .onTapGesture {
                            focusedRegion = region.id
                        }
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                remove(region.id)
                            }
                        }
                }
                if let draft {
                    let rect = denormalized(draft, in: frame)
                    Rectangle()
                        .fill(.white.opacity(0.2))
                        .strokeBorder(.white, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        draft = normalized(from: value.startLocation, to: value.location, in: frame)
                    }
                    .onEnded { _ in
                        if let draft, draft.width > 0.01, draft.height > 0.01, let selected {
                            regionsByFile[selected, default: []].append(RedactionRegion(rect: draft, source: .manual))
                        }
                        draft = nil
                    }
            )
            .overlay {
                if image == nil {
                    ProgressView()
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.delete) {
            guard let focusedRegion else { return .ignored }
            remove(focusedRegion)
            return .handled
        }
    }

    private func fittedRect(in size: CGSize) -> CGRect {
        guard let image, image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = min(size.width / Double(image.width), size.height / Double(image.height))
        let width = Double(image.width) * scale
        let height = Double(image.height) * scale
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func denormalized(_ rect: CGRect, in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + rect.minX * frame.width, y: frame.minY + rect.minY * frame.height, width: rect.width * frame.width, height: rect.height * frame.height)
    }

    private func normalized(from start: CGPoint, to end: CGPoint, in frame: CGRect) -> CGRect {
        func unit(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(max((point.x - frame.minX) / frame.width, 0), 1), y: min(max((point.y - frame.minY) / frame.height, 0), 1))
        }
        let a = unit(start), b = unit(end)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    private func color(for source: RedactionRegion.Source) -> Color {
        switch source {
        case .face: .pink
        case .text: .cyan
        case .manual: .white
        }
    }

    // MARK: - Controls

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drag across the image to cover an area. Tap a box and press Delete to remove it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Picker("Style", selection: $style) {
                    ForEach(RedactionStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if style != .blackBox {
                    VStack(alignment: .leading) {
                        Text("Strength")
                        Slider(value: $strength, in: 0.5...3)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Find Automatically")
                        .font(.headline)
                    HStack {
                        Button("Faces", systemImage: "face.dashed") { detect(faces: true, text: false) }
                        Button("Text", systemImage: "text.viewfinder") { detect(faces: false, text: true) }
                    }
                    .disabled(image == nil || isDetecting)
                    if isDetecting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("\(regions.count) areas covered")
                        .font(.headline)
                    legend("Faces", color: .pink)
                    legend("Text", color: .cyan)
                    legend("Drawn by hand", color: .white)
                }

                HStack {
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        if let selected {
                            _ = regionsByFile[selected]?.popLast()
                        }
                    }
                    Button("Clear", systemImage: "trash", role: .destructive) {
                        if let selected {
                            regionsByFile[selected] = []
                        }
                    }
                }
                .disabled(regions.isEmpty)

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Every Image")
                        .font(.headline)
                    Text("Covers every face in all \(files.count) images with the current style and saves copies of those that had faces.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let batchProgress {
                        ProgressView(value: Double(batchProgress.done), total: Double(max(batchProgress.total, 1)))
                        Button("Stop", systemImage: "stop.fill") {
                            batchTask?.cancel()
                        }
                    } else {
                        Button("Redact All Faces", systemImage: "person.2.crop.square.stack", action: redactAll)
                    }
                }

                if let message {
                    Label(message, systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
    }

    private func legend(_ title: LocalizedStringKey, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(color == .white ? Color.secondary : color, style: StrokeStyle(lineWidth: 2, dash: [4, 2]))
                .frame(width: 14, height: 10)
        }
        .font(.caption)
    }

    // MARK: - Actions

    private func remove(_ id: RedactionRegion.ID) {
        guard let selected else { return }
        regionsByFile[selected]?.removeAll { $0.id == id }
        focusedRegion = nil
    }

    private func detect(faces: Bool, text: Bool) {
        guard let image, let selected else { return }
        isDetecting = true
        Task {
            let found = await Redactor.detect(in: image, faces: faces, text: text)
            regionsByFile[selected, default: []] += found
            message = found.isEmpty ? nil : String(localized: "Found \(found.count) areas")
            isDetecting = false
        }
    }

    private func saveCurrent() {
        guard let preview, let selected, let outputFolder else { return }
        do {
            try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
            let file = Redactor.outputURL(for: selected, in: outputFolder)
            try VideoAnalysis.writeJPEG(preview, to: file)
            message = String(localized: "Saved \(file.lastPathComponent)")
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

    private func redactAll() {
        guard let outputFolder else { return }
        let files = files
        let style = style
        let strength = strength
        batchProgress = (0, files.count)
        message = nil
        batchTask = Task {
            do {
                let count = try await Redactor.redactFaces(in: files, style: style, strength: strength, to: outputFolder) { done, total in
                    await MainActor.run {
                        batchProgress = (done, total)
                    }
                }
                message = String(localized: "Redacted faces in \(count) images")
                FileRevealer.reveal([outputFolder])
            } catch is CancellationError {
                message = nil
            } catch {
                session.errorMessage = error.localizedDescription
            }
            batchProgress = nil
        }
    }
}
