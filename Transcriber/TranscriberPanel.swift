import AVKit
import Speech
import SwiftUI

/// Turns the speech in the job's videos into searchable, timestamped transcripts on device.
/// Click a line to play the video from there, and save subtitles as SRT or WebVTT.
struct TranscriberPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var videos: [URL] = []
    @State private var transcripts: [String: Transcript] = [:]
    @State private var selected: URL?
    @State private var player: AVPlayer?
    @State private var locales: [Locale] = []
    @State private var localeID = Locale.current.identifier
    @State private var query = ""
    @State private var progress: (done: Int, total: Int, current: String)?
    @State private var failures: [String: String] = [:]
    @State private var task: Task<Void, Never>?
    @State private var saved: URL?

    private var current: Transcript? {
        selected.flatMap { transcripts[$0.lastPathComponent] }
    }

    /// Lines across every transcript that contain the search text.
    private var matches: [(file: URL, line: TranscriptLine)] {
        guard !query.isEmpty else { return [] }
        return videos.flatMap { video in
            (transcripts[video.lastPathComponent]?.lines ?? [])
                .filter { $0.text.localizedStandardContains(query) }
                .map { (file: video, line: $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if videos.isEmpty {
                ContentUnavailableView("No Videos", systemImage: "waveform", description: Text("Downloaded videos for this job appear here."))
            } else {
                controls
                Divider()
                HStack(spacing: 0) {
                    videoList
                        .frame(width: 240)
                    Divider()
                    if query.isEmpty {
                        detail
                    } else {
                        searchResults
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Search everything said")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Save", systemImage: "square.and.arrow.down") {
                    Button("Subtitles for This Video (.srt)") { saveSubtitles(vtt: false) }
                        .disabled(current == nil)
                    Button("Subtitles for This Video (.vtt)") { saveSubtitles(vtt: true) }
                        .disabled(current == nil)
                    Button("All Transcripts (.txt)", action: saveAll)
                        .disabled(transcripts.isEmpty)
                }
            }
        }
        .task {
            guard let folder = session.jobFolder else { return }
            videos = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .filter(LocalImageLoader.isVideo)
                .sorted { $0.lastPathComponent > $1.lastPathComponent } ?? []
            transcripts = VideoTranscriber.loadCache(in: folder)
            selected = videos.first
            locales = await SpeechTranscriber.supportedLocales.sorted { name(of: $0) < name(of: $1) }
            if let match = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) {
                localeID = match.identifier
            }
        }
        .onChange(of: selected) {
            player?.pause()
            player = selected.map { AVPlayer(url: $0) }
        }
        .onDisappear {
            task?.cancel()
            player?.pause()
        }
    }

    // MARK: - Pieces

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Spoken language", selection: $localeID) {
                ForEach(locales, id: \.identifier) { locale in
                    Text(name(of: locale)).tag(locale.identifier)
                }
            }
            .frame(maxWidth: 280)
            Spacer()
            if let progress {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    .frame(maxWidth: 180)
                Text("\(progress.done) of \(progress.total) · \(progress.current)")
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                Button("Stop", systemImage: "stop.fill") {
                    task?.cancel()
                }
            } else {
                Button("Transcribe This Video", systemImage: "waveform") {
                    if let selected { run([selected]) }
                }
                .disabled(selected == nil)
                Button("Transcribe All (\(pendingCount))", systemImage: "waveform.badge.plus") {
                    run(videos.filter { transcripts[$0.lastPathComponent] == nil })
                }
                .buttonStyle(.glassProminent)
                .disabled(pendingCount == 0)
            }
        }
        .padding()
    }

    private var pendingCount: Int {
        videos.count { transcripts[$0.lastPathComponent] == nil }
    }

    private var videoList: some View {
        List(videos, id: \.self, selection: $selected) { video in
            HStack(spacing: 10) {
                LocalThumbnail(file: video, maxPixelSize: 160)
                    .frame(width: 56, height: 40)
                    .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.lastPathComponent)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let transcript = transcripts[video.lastPathComponent] {
                        Text(transcript.lines.isEmpty ? "No speech" : "\(transcript.lines.count) lines")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if let failure = failures[video.lastPathComponent] {
                        Text(failure)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    } else {
                        Text("Not transcribed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .tag(video)
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var detail: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: player)
                .frame(minHeight: 220, maxHeight: 340)
            Divider()
            if let current {
                if current.lines.isEmpty {
                    ContentUnavailableView("No Speech Found", systemImage: "speaker.slash")
                } else {
                    List(current.lines) { line in
                        lineRow(line)
                            .contentShape(.rect)
                            .onTapGesture {
                                play(from: line.start)
                            }
                            .contextMenu {
                                Button("Copy Line", systemImage: "doc.on.doc") {
                                    Pasteboard.copy(line.text)
                                }
                                Button("Copy Whole Transcript", systemImage: "doc.on.doc.fill") {
                                    Pasteboard.copy(current.fullText)
                                }
                            }
                    }
                    .listStyle(.plain)
                }
            } else {
                ContentUnavailableView("Not Transcribed Yet", systemImage: "waveform", description: Text("Choose Transcribe This Video. Speech is recognized on this device; nothing is uploaded."))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func lineRow(_ line: TranscriptLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(VideoDetails.format(seconds: line.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tint)
                .frame(width: 52, alignment: .trailing)
            Text(line.text)
                .textSelection(.enabled)
        }
    }

    private var searchResults: some View {
        List(matches, id: \.line.id) { match in
            VStack(alignment: .leading, spacing: 2) {
                Text(match.file.lastPathComponent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                lineRow(match.line)
            }
            .contentShape(.rect)
            .onTapGesture {
                query = ""
                selected = match.file
                Task {
                    // Waits for the new player before seeking.
                    try? await Task.sleep(for: .milliseconds(200))
                    play(from: match.line.start)
                }
            }
        }
        .overlay {
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    // MARK: - Actions

    private func name(of locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    private func play(from seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player?.play()
    }

    private func run(_ files: [URL]) {
        guard let folder = session.jobFolder, !files.isEmpty else { return }
        let locale = Locale(identifier: localeID)
        progress = (0, files.count, files[0].lastPathComponent)
        task = Task {
            for (offset, file) in files.enumerated() {
                if Task.isCancelled { break }
                progress = (offset, files.count, file.lastPathComponent)
                do {
                    let transcript = try await VideoTranscriber.transcribe(file, locale: locale)
                    transcripts[file.lastPathComponent] = transcript
                    failures[file.lastPathComponent] = nil
                    VideoTranscriber.saveCache(transcripts, in: folder)
                } catch is CancellationError {
                    break
                } catch {
                    failures[file.lastPathComponent] = error.localizedDescription
                }
            }
            progress = nil
        }
    }

    private func saveSubtitles(vtt: Bool) {
        guard let current, let selected, let folder = session.jobFolder else { return }
        let file = folder.appending(path: selected.deletingPathExtension().lastPathComponent + (vtt ? ".vtt" : ".srt"))
        write(vtt ? VideoTranscriber.vtt(current) : VideoTranscriber.srt(current), to: file)
    }

    private func saveAll() {
        guard let folder = session.jobFolder else { return }
        let ordered = videos.compactMap { transcripts[$0.lastPathComponent] }
        write(VideoTranscriber.text(ordered), to: folder.appending(path: "Transcripts.txt"))
    }

    private func write(_ text: String, to file: URL) {
        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
