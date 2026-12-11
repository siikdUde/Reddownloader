import Charts
import SwiftUI

/// Examines one saved image at a time for signs of editing: an error level, noise, or edge view
/// that can be wiped across the original, a histogram, and a list of findings.
struct TamperAnalysisPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var files: [URL] = []
    @State private var selected: URL?
    @State private var view = TamperView.errorLevel
    @State private var amplification = 1.0
    @State private var analysis: CGImage?
    @State private var original: CGImage?
    @State private var report: TamperReport?
    @State private var wipe = 0.5
    @State private var saved: URL?

    var body: some View {
        VStack(spacing: 0) {
            if files.isEmpty {
                ContentUnavailableView("No Images", systemImage: "photo", description: Text("Downloaded images for this job appear here."))
            } else {
                strip
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    viewer
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    sidebar
                        .frame(width: 300)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("View", selection: $view) {
                    ForEach(TamperView.allCases) { view in
                        Text(view.title).tag(view)
                    }
                }
                .pickerStyle(.segmented)
                Button("Save Analysis", systemImage: "square.and.arrow.down", action: save)
                    .disabled(analysis == nil)
            }
        }
        .task {
            files = Self.images(in: ExportItem.items(from: session))
            selected = files.first
        }
        .task(id: selected) {
            guard let selected else { return }
            report = nil
            saved = nil
            original = await LocalImageLoader.image(for: selected, maxPixelSize: 1600)
            report = await TamperAnalysis.report(for: selected)
        }
        .task(id: RenderKey(file: selected, view: view, amplification: amplification)) {
            guard let selected else { return }
            // Waits briefly so dragging the slider doesn't queue a render per step.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let rendered = await TamperAnalysis.render(selected, view: view, amplification: amplification)
            guard !Task.isCancelled else { return }
            analysis = rendered
        }
    }

    private struct RenderKey: Hashable {
        let file: URL?
        let view: TamperView
        let amplification: Double
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(files, id: \.self) { file in
                    GalleryThumbnail(file: file, isVideo: false, isSelected: file == selected) {
                        selected = file
                    }
                }
            }
            .padding(10)
        }
        .scrollIndicators(.hidden)
        .frame(height: 92)
    }

    /// The analysis on the left of the wipe line and the original on the right.
    private var viewer: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let original {
                    Image(decorative: original, scale: 1)
                        .resizable()
                        .scaledToFit()
                }
                if let analysis {
                    Image(decorative: analysis, scale: 1)
                        .resizable()
                        .scaledToFit()
                        // The mask spans the whole viewer so it lines up with the wipe handle.
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: geometry.size.width * wipe)
                        }
                }
                Rectangle()
                    .fill(.white)
                    .frame(width: 2)
                    .shadow(radius: 3)
                    .position(x: geometry.size.width * wipe, y: geometry.size.height / 2)
                    .frame(height: geometry.size.height)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                wipe = min(max(value.location.x / max(geometry.size.width, 1), 0), 1)
            })
            .overlay(alignment: .topLeading) {
                Text(view.title)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: .capsule)
                    .padding(10)
            }
            .overlay(alignment: .topTrailing) {
                Text("Original")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: .capsule)
                    .padding(10)
            }
            .accessibilityElement()
            .accessibilityLabel(Text("Comparison of \(String(localized: view.title)) view and original"))
            .accessibilityValue(Text(wipe, format: .percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                wipe = min(max(wipe + (direction == .increment ? 0.1 : -0.1), 0), 1)
            }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(view.explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading) {
                    Text("Amplification \(amplification, format: .number.precision(.fractionLength(1)))×")
                        .monospacedDigit()
                    Slider(value: $amplification, in: 0.5...4, step: 0.5)
                }

                if let report {
                    Text("\(report.width) × \(report.height) analyzed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Findings")
                        .font(.headline)
                    ForEach(report.findings) { finding in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(finding.title)
                                    .bold()
                                Text(finding.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: symbol(for: finding.level))
                                .foregroundStyle(tint(for: finding.level))
                        }
                    }
                    Text("Histogram")
                        .font(.headline)
                    histogram(report.histogram)
                    Text("These signals point at places to look closer. None proves an image was edited, and an innocent re-save can trigger them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView("Analyzing…")
                }

                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout)
                }
            }
            .padding()
        }
    }

    private func histogram(_ histogram: TamperReport.Histogram) -> some View {
        let channels: [(name: String, values: [Int])] = [("Red", histogram.red), ("Green", histogram.green), ("Blue", histogram.blue)]
        let points = channels.flatMap { channel in
            stride(from: 0, to: 256, by: 2).map { (channel: channel.name, level: $0, count: channel.values[$0] + channel.values[$0 + 1]) }
        }
        return Chart(points.indices, id: \.self) { index in
            let point = points[index]
            AreaMark(x: .value("Level", point.level), y: .value("Pixels", point.count), stacking: .unstacked)
                .foregroundStyle(by: .value("Channel", point.channel))
                .opacity(0.45)
        }
        .chartForegroundStyleScale(["Red": Color.red, "Green": Color.green, "Blue": Color.blue])
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: 110)
    }

    private func symbol(for level: TamperReport.Finding.Level) -> String {
        switch level {
        case .info: "info.circle.fill"
        case .caution: "exclamationmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    private func tint(for level: TamperReport.Finding.Level) -> Color {
        switch level {
        case .info: .blue
        case .caution: .orange
        case .warning: .red
        }
    }

    private func save() {
        guard let analysis, let selected, let folder = session.jobFolder?.appending(path: "Forensics", directoryHint: .isDirectory) else { return }
        let name = "\(selected.deletingPathExtension().lastPathComponent) \(String(localized: view.title)).jpg"
        let file = folder.appending(path: name)
        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try VideoAnalysis.writeJPEG(analysis, to: file)
                saved = file
                FileRevealer.reveal([file])
            } catch {
                session.errorMessage = error.localizedDescription
            }
        }
    }

    private static func images(in items: [ExportItem]) -> [URL] {
        items.flatMap(\.files).filter { ["jpg", "jpeg", "png", "webp", "heic"].contains($0.pathExtension.lowercased()) }
    }
}
