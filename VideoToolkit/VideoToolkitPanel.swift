import AVKit
import SwiftUI

/// Trims a downloaded video and exports the clip as a smaller video, a silent video, its sound
/// alone, or an animated GIF. Exports go to "Edited" in the job's folder.
struct VideoToolkitPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var videos: [URL] = []
    @State private var selected: URL?
    @State private var player: AVPlayer?
    @State private var duration = 0.0
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var strip: [VideoFrame] = []
    @State private var output = VideoOutput.video
    @State private var quality = VideoQuality.hd720
    @State private var gif = GIFSettings()
    @State private var progress: Double?
    @State private var task: Task<Void, Never>?
    @State private var exports: [URL] = []

    private var outputFolder: URL? {
        session.jobFolder?.appending(path: "Edited", directoryHint: .isDirectory)
    }

    var body: some View {
        VStack(spacing: 0) {
            if videos.isEmpty {
                ContentUnavailableView("No Videos", systemImage: "film", description: Text("Downloaded videos for this job appear here."))
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(videos, id: \.self) { video in
                            GalleryThumbnail(file: video, isVideo: true, isSelected: video == selected) {
                                selected = video
                            }
                        }
                    }
                    .padding(10)
                }
                .scrollIndicators(.hidden)
                .frame(height: 92)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                        VideoPlayer(player: player)
                            .frame(height: 300)
                            .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        trimCard
                        outputCard
                        exportRow
                        if !exports.isEmpty {
                            exportsCard
                        }
                    }
                    .padding()
                }
            }
        }
        .task {
            guard let folder = session.jobFolder else { return }
            videos = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .filter(LocalImageLoader.isVideo)
                .sorted { $0.lastPathComponent > $1.lastPathComponent } ?? []
            selected = videos.first
        }
        .task(id: selected) {
            guard let selected else { return }
            player?.pause()
            player = AVPlayer(url: selected)
            strip = []
            let details = await VideoAnalysis.details(of: selected)
            duration = details.duration
            start = 0
            end = details.duration
            strip = await VideoAnalysis.frames(of: selected, count: 10, maxPixelSize: 200, duration: details.duration)
        }
        .onDisappear {
            player?.pause()
            task?.cancel()
        }
    }

    // MARK: - Trim

    private var trimCard: some View {
        InsightCard(title: "Trim", systemImage: "timeline.selection") {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(strip) { frame in
                            Image(decorative: frame.image, scale: 1)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width / Double(max(strip.count, 1)), height: 54)
                                .clipped()
                        }
                    }
                    .frame(height: 54)
                    .background(.quaternary)
                    // Dims what's trimmed away.
                    if duration > 0 {
                        Rectangle()
                            .fill(.black.opacity(0.55))
                            .frame(width: geometry.size.width * start / duration)
                        Rectangle()
                            .fill(.black.opacity(0.55))
                            .frame(width: geometry.size.width * (duration - end) / duration)
                            .offset(x: geometry.size.width * end / duration)
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(.yellow, lineWidth: 3)
                            .frame(width: max(geometry.size.width * (end - start) / duration, 6))
                            .offset(x: geometry.size.width * start / duration)
                    }
                }
                .clipShape(.rect(cornerRadius: 6))
            }
            .frame(height: 54)

            if duration > 0 {
                LabeledContent {
                    Slider(value: $start, in: 0...duration) { editing in
                        if !editing { seek(to: start) }
                    }
                } label: {
                    Text("In \(VideoDetails.format(seconds: start))")
                        .monospacedDigit()
                        .frame(width: 80, alignment: .leading)
                }
                LabeledContent {
                    Slider(value: $end, in: 0...duration) { editing in
                        if !editing { seek(to: end) }
                    }
                } label: {
                    Text("Out \(VideoDetails.format(seconds: end))")
                        .monospacedDigit()
                        .frame(width: 80, alignment: .leading)
                }
                HStack {
                    Button("Set In at Playhead", systemImage: "arrow.right.to.line") {
                        start = min(playhead, end)
                    }
                    Button("Set Out at Playhead", systemImage: "arrow.left.to.line") {
                        end = max(playhead, start)
                    }
                    Button("Play Selection", systemImage: "play.fill") {
                        seek(to: start)
                        player?.play()
                    }
                    Spacer()
                    Text("Clip \(VideoDetails.format(seconds: max(end - start, 0)))")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.bordered)
            }
        }
        .onChange(of: start) {
            if start > end { end = start }
        }
        .onChange(of: end) {
            if end < start { start = end }
        }
    }

    private var playhead: Double {
        let seconds = player?.currentTime().seconds ?? 0
        return seconds.isFinite ? seconds : 0
    }

    // MARK: - Output

    private var outputCard: some View {
        InsightCard(title: "Make", systemImage: "square.and.arrow.down") {
            Picker("Output", selection: $output) {
                ForEach(VideoOutput.allCases) { output in
                    Label(String(localized: output.title), systemImage: output.systemImage).tag(output)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch output {
            case .video, .muted:
                Picker("Size", selection: $quality) {
                    ForEach(VideoQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
                .pickerStyle(.segmented)
            case .audio:
                Text("Saves the clip’s sound as an AAC audio file.")
                    .foregroundStyle(.secondary)
            case .gif:
                LabeledContent("Frames per second") {
                    Picker("Frames per second", selection: $gif.framesPerSecond) {
                        ForEach([8.0, 12.0, 15.0, 24.0], id: \.self) { Text("\(Int($0))").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                LabeledContent("Width") {
                    Picker("Width", selection: $gif.width) {
                        ForEach([320, 480, 640, 800], id: \.self) { Text("\($0) px").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if end - start > GIFSettings.maximumSeconds {
                    Label("GIFs stop after \(Int(GIFSettings.maximumSeconds)) seconds.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var exportRow: some View {
        HStack(spacing: 12) {
            if let progress {
                ProgressView(value: progress)
                    .frame(maxWidth: 260)
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                Button("Stop", systemImage: "stop.fill") {
                    task?.cancel()
                }
            } else {
                Button("Export \(String(localized: output.title))", systemImage: "square.and.arrow.down.fill", action: export)
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(selected == nil || end - start < 0.1)
            }
        }
    }

    private var exportsCard: some View {
        InsightCard(title: "Exported", systemImage: "checkmark.circle") {
            ForEach(exports, id: \.self) { file in
                HStack {
                    Image(systemName: "doc.fill")
                        .foregroundStyle(.tint)
                    Text(file.lastPathComponent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0).formatted(.byteCount(style: .file)))
                        .foregroundStyle(.secondary)
                    Button("Quick Look", systemImage: "eye") {
                        session.preview(file, among: exports)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    Button(FileRevealer.actionTitle, systemImage: "folder") {
                        FileRevealer.reveal([file])
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    // MARK: - Actions

    private func seek(to seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func export() {
        guard let selected, let outputFolder else { return }
        let range = start...end
        let destination = VideoEditor.outputURL(for: selected, output: output, range: range, in: outputFolder)
        let output = output
        let quality = quality
        let gif = gif
        player?.pause()
        progress = 0
        task = Task {
            do {
                try await VideoEditor.export(selected, range: range, output: output, quality: quality, gif: gif, to: destination) { value in
                    await MainActor.run {
                        progress = value
                    }
                }
                exports.insert(destination, at: 0)
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: destination)
            } catch {
                try? FileManager.default.removeItem(at: destination)
                if !Task.isCancelled {
                    session.errorMessage = error.localizedDescription
                }
            }
            progress = nil
        }
    }
}
