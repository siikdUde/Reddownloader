import MapKit
import SwiftUI

/// Pulls evenly spaced stills out of the job's downloaded videos, so a clip can be reviewed at a
/// glance, and saves them as separate frames or one contact sheet. Also shows the recording
/// device, date, and place phones embed in their videos.
struct VideoFramesPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var videos: [URL] = []
    @State private var selected: URL?
    @State private var frameCount = 12
    @State private var details: VideoDetails?
    @State private var frames: [VideoFrame] = []
    @State private var isExtracting = false
    @State private var focusedFrame: VideoFrame.ID?
    @State private var savedURL: URL?

    private static let frameCounts = [6, 9, 12, 16, 24, 36]

    var body: some View {
        VStack(spacing: 0) {
            if videos.isEmpty {
                ContentUnavailableView("No Videos", systemImage: "film", description: Text("Downloaded videos for this job appear here."))
            } else {
                videoStrip
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                        if let selected, let details {
                            detailsCard(selected, details)
                        }
                        framesGrid
                        if let savedURL {
                            Label("Saved to \(savedURL.lastPathComponent)", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                    .padding()
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Frames", selection: $frameCount) {
                    ForEach(Self.frameCounts, id: \.self) { count in
                        Text("\(count) frames").tag(count)
                    }
                }
                Button("Save Frames", systemImage: "photo.stack", action: saveFrames)
                    .disabled(frames.isEmpty || isExtracting)
                Button("Save Contact Sheet", systemImage: "rectangle.split.3x3", action: saveContactSheet)
                    .disabled(frames.isEmpty || isExtracting)
            }
        }
        .task {
            videos = Self.videoFiles(in: session.jobFolder)
            selected = videos.first
        }
        .task(id: ExtractionKey(file: selected, count: frameCount)) {
            await extract()
        }
    }

    private struct ExtractionKey: Hashable {
        let file: URL?
        let count: Int
    }

    // MARK: - Pieces

    private var videoStrip: some View {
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
    }

    private func detailsCard(_ file: URL, _ details: VideoDetails) -> some View {
        InsightCard(title: "\(file.lastPathComponent)", systemImage: "film") {
            HStack(alignment: .top, spacing: Theme.cardSpacing) {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Length", value: VideoDetails.format(seconds: details.duration))
                    if details.width > 0 {
                        LabeledContent("Picture", value: "\(details.width) × \(details.height)")
                    }
                    if details.frameRate > 0 {
                        LabeledContent("Frame rate") {
                            Text("\(details.frameRate, format: .number.precision(.fractionLength(0...2))) fps")
                        }
                    }
                    if let device = details.device {
                        LabeledContent("Recorded with", value: device)
                    }
                    if let software = details.software {
                        LabeledContent("Software", value: software)
                    }
                    if let creationDate = details.creationDate {
                        LabeledContent("Recorded") {
                            Text(creationDate, format: .dateTime.year().month().day().hour().minute())
                        }
                    }
                    if details.device == nil, details.creationDate == nil, details.coordinate == nil {
                        Text("No recording device, date, or location embedded.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 360, alignment: .leading)

                if let coordinate = details.coordinate {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Recorded here", systemImage: "location.fill")
                            .font(.callout.bold())
                            .foregroundStyle(.red)
                        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000))) {
                            Marker(file.lastPathComponent, systemImage: "video.fill", coordinate: coordinate)
                                .tint(.red)
                        }
                        .frame(height: 180)
                        .clipShape(.rect(cornerRadius: Theme.cardRadius))
                        .id(file)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var framesGrid: some View {
        if isExtracting && frames.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("Pulling \(frameCount) frames…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 200)
        } else if frames.isEmpty {
            Text("Couldn’t read frames from this video.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 200)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(frames) { frame in
                    frameTile(frame)
                }
            }
            .opacity(isExtracting ? 0.5 : 1)
            .animation(Theme.animation, value: isExtracting)
        }
    }

    private func frameTile(_ frame: VideoFrame) -> some View {
        Image(decorative: frame.image, scale: 1)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity)
            .background(.black)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(alignment: .bottomLeading) {
                Text(frame.timestamp)
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: .capsule)
                    .padding(8)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.tint, lineWidth: focusedFrame == frame.id ? 3 : 0)
            }
            .onTapGesture {
                focusedFrame = frame.id
            }
            .contextMenu {
                Button("Save This Frame", systemImage: "square.and.arrow.down") {
                    save([frame])
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(Text("Frame at \(frame.timestamp)"))
    }

    // MARK: - Actions

    private func extract() async {
        guard let selected else { return }
        isExtracting = true
        savedURL = nil
        focusedFrame = nil
        let loaded = await VideoAnalysis.details(of: selected)
        guard !Task.isCancelled else { return }
        details = loaded
        let extracted = await VideoAnalysis.frames(of: selected, count: frameCount, duration: loaded.duration)
        guard !Task.isCancelled else { return }
        withAnimation(Theme.animation) {
            frames = extracted
        }
        isExtracting = false
    }

    private var framesFolder: URL? {
        session.jobFolder?.appending(path: "Frames", directoryHint: .isDirectory)
    }

    private func saveFrames() {
        save(frames)
    }

    private func save(_ frames: [VideoFrame]) {
        guard let selected, let framesFolder else { return }
        let baseName = selected.deletingPathExtension().lastPathComponent
        Task {
            do {
                let folder = try await VideoAnalysis.save(frames, named: baseName, in: framesFolder)
                savedURL = folder
                FileRevealer.reveal([folder])
            } catch {
                session.errorMessage = error.localizedDescription
            }
        }
    }

    private func saveContactSheet() {
        guard let selected, let framesFolder, let details else { return }
        let baseName = selected.deletingPathExtension().lastPathComponent
        let file = framesFolder.appending(path: "\(baseName) Contact Sheet.jpg")
        var subtitle = [VideoDetails.format(seconds: details.duration), "\(details.width)×\(details.height)", "\(frames.count) frames"]
        if let device = details.device {
            subtitle.append(device)
        }
        let frames = frames
        Task {
            do {
                try await VideoAnalysis.saveContactSheet(frames, title: selected.lastPathComponent, subtitle: subtitle.joined(separator: "  ·  "), to: file)
                savedURL = file
                FileRevealer.reveal([file])
            } catch {
                session.errorMessage = error.localizedDescription
            }
        }
    }

    private static func videoFiles(in folder: URL?) -> [URL] {
        guard let folder else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter(LocalImageLoader.isVideo)
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
