import AVKit
import SwiftUI

/// The job's downloaded media, full size: a large viewer with a filmstrip underneath. Use the
/// arrow keys to move, the space bar to start a slideshow, and double-click to zoom.
struct GalleryPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var files: [URL] = []
    @State private var index = 0
    @State private var kind = GalleryKind.all
    @State private var isPlaying = false
    @State private var interval = 3.0
    @State private var zoom = 1.0
    @State private var player: AVPlayer?

    nonisolated private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "webm"]

    private var shown: [URL] {
        switch kind {
        case .all: files
        case .images: files.filter { !Self.isVideo($0) }
        case .videos: files.filter(Self.isVideo)
        }
    }

    var body: some View {
        let shown = shown

        VStack(spacing: 0) {
            if shown.isEmpty {
                ContentUnavailableView("No Media", systemImage: "photo.on.rectangle", description: Text("Downloaded images and videos for this job appear here."))
            } else {
                let current = shown[min(index, shown.count - 1)]
                viewer(current)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.92))
                    .overlay(alignment: .bottomLeading) { caption(current, position: min(index, shown.count - 1), total: shown.count) }
                filmstrip(shown)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Show", selection: $kind) {
                    ForEach(GalleryKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Speed", selection: $interval) {
                    Text("2 s").tag(2.0)
                    Text("3 s").tag(3.0)
                    Text("5 s").tag(5.0)
                    Text("8 s").tag(8.0)
                }
                Button(isPlaying ? "Pause Slideshow" : "Play Slideshow", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    isPlaying.toggle()
                }
                .keyboardShortcut(.space, modifiers: [])
                .contentTransition(.symbolEffect(.replace))
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.rightArrow) { step(1, count: shown.count); return .handled }
        .onKeyPress(.leftArrow) { step(-1, count: shown.count); return .handled }
        .task {
            files = Self.mediaFiles(in: session.jobFolder)
        }
        .task(id: isPlaying) {
            // The slideshow advances every few seconds until paused or the panel closes.
            while isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard isPlaying else { break }
                step(1, count: self.shown.count)
            }
        }
        .onChange(of: kind) {
            index = 0
        }
        .onDisappear {
            player?.pause()
        }
    }

    @ViewBuilder
    private func viewer(_ file: URL) -> some View {
        Group {
            if Self.isVideo(file) {
                VideoPlayer(player: player)
                    .task(id: file) {
                        player?.pause()
                        let next = AVPlayer(url: file)
                        player = next
                        next.play()
                    }
            } else {
                LocalThumbnail(file: file, maxPixelSize: 2800, contentMode: .fit)
                    .scaleEffect(zoom)
                    .gesture(MagnifyGesture().onChanged { zoom = min(max($0.magnification, 1), 5) })
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(duration: 0.35)) {
                            zoom = zoom > 1 ? 1 : 2.5
                        }
                    }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(file.lastPathComponent)
                    .accessibilityAction(named: Text(zoom > 1 ? "Zoom Out" : "Zoom In")) {
                        zoom = zoom > 1 ? 1 : 2.5
                    }
                    .onChange(of: file) {
                        zoom = 1
                    }
            }
        }
        .id(file)
        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.03)), removal: .opacity))
        .animation(.smooth(duration: 0.45), value: file)
    }

    private func caption(_ file: URL, position: Int, total: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(position + 1) of \(total)")
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(file.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Button(FileRevealer.actionTitle, systemImage: "folder") {
                FileRevealer.reveal([file])
            }
            .labelStyle(.iconOnly)
            Button("Quick Look", systemImage: "eye") {
                session.preview(file, among: shown)
            }
            .labelStyle(.iconOnly)
        }
        .font(.callout)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(14)
    }

    private func filmstrip(_ shown: [URL]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(shown.indices, id: \.self) { position in
                        GalleryThumbnail(file: shown[position], isVideo: Self.isVideo(shown[position]), isSelected: position == index) {
                            index = position
                        }
                        .id(position)
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)
            .frame(height: 92)
            .onChange(of: index) { _, position in
                withAnimation(.smooth) {
                    proxy.scrollTo(position, anchor: .center)
                }
            }
        }
    }

    private func step(_ offset: Int, count: Int) {
        guard count > 0 else { return }
        index = (index + offset + count) % count
    }

    nonisolated private static func isVideo(_ file: URL) -> Bool {
        videoExtensions.contains(file.pathExtension.lowercased())
    }

    private static func mediaFiles(in folder: URL?) -> [URL] {
        guard let folder else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { ImageFingerprint.imageExtensions.contains($0.pathExtension.lowercased()) || isVideo($0) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
