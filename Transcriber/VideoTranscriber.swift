import AVFoundation
import Foundation
import Speech

/// One spoken phrase and when it was said.
nonisolated struct TranscriptLine: Codable, Hashable, Identifiable, Sendable {
    let start: Double
    let end: Double
    let text: String

    var id: Double { start }
}

/// Everything said in one video.
nonisolated struct Transcript: Codable, Identifiable, Sendable {
    let file: String
    let locale: String
    let lines: [TranscriptLine]
    let modified: Date

    var id: String { file }
    var fullText: String { lines.map(\.text).joined(separator: " ") }
}

/// Transcribes the speech in downloaded videos on device with `SpeechAnalyzer`, caching results
/// beside the videos so each file is only transcribed once.
nonisolated enum VideoTranscriber {
    static let cacheName = ".reddownloader-transcripts.json"

    enum Failure: LocalizedError {
        case unsupportedLanguage(String)
        case noAudio

        var errorDescription: String? {
            switch self {
            case .unsupportedLanguage(let name): String(localized: "On-device transcription isn’t available for \(name).")
            case .noAudio: String(localized: "This video has no sound.")
            }
        }
    }

    static func loadCache(in folder: URL) -> [String: Transcript] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: folder.appending(path: cacheName)) else { return [:] }
        return (try? decoder.decode([String: Transcript].self, from: data)) ?? [:]
    }

    static func saveCache(_ cache: [String: Transcript], in folder: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(cache).write(to: folder.appending(path: cacheName), options: .atomic)
    }

    /// The transcriber for a language, after making sure its on-device model is installed.
    @concurrent
    static func prepare(locale: Locale) async throws -> SpeechTranscriber {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure.unsupportedLanguage(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .timeIndexedTranscriptionWithAlternatives)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        return transcriber
    }

    /// Transcribes one video's sound track.
    @concurrent
    static func transcribe(_ file: URL, locale: Locale) async throws -> Transcript {
        let transcriber = try await prepare(locale: locale)
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Failure.noAudio }
        let provider = try await AssetInputSequenceProvider.provider(from: asset, track: track, compatibleWith: [transcriber], priority: .userInitiated)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        // Results arrive on their own sequence while the analyzer reads the audio.
        let collector = Task {
            var lines: [TranscriptLine] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let start = result.range.start.seconds
                let end = result.range.end.seconds
                lines.append(TranscriptLine(start: start.isFinite ? start : 0, end: end.isFinite ? end : 0, text: text))
            }
            return lines
        }

        do {
            if let last = try await analyzer.analyzeSequence(provider.analyzerInputs) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            collector.cancel()
            throw error
        }
        let lines = try await collector.value.sorted { $0.start < $1.start }
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        return Transcript(file: file.lastPathComponent, locale: locale.identifier, lines: lines, modified: modified)
    }

    // MARK: - Subtitles

    /// "00:01:02,345" for SRT, or "00:01:02.345" for WebVTT.
    static func timestamp(_ seconds: Double, separator: Character) -> String {
        let milliseconds = Int((max(seconds, 0) * 1000).rounded())
        let hours = milliseconds / 3_600_000
        let minutes = milliseconds % 3_600_000 / 60_000
        let secs = milliseconds % 60_000 / 1000
        let millis = milliseconds % 1000
        return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, secs, String(separator), millis)
    }

    static func srt(_ transcript: Transcript) -> String {
        transcript.lines.enumerated().map { index, line in
            "\(index + 1)\n\(timestamp(line.start, separator: ",")) --> \(timestamp(max(line.end, line.start + 1), separator: ","))\n\(line.text)\n"
        }
        .joined(separator: "\n")
    }

    static func vtt(_ transcript: Transcript) -> String {
        "WEBVTT\n\n" + transcript.lines.map { line in
            "\(timestamp(line.start, separator: ".")) --> \(timestamp(max(line.end, line.start + 1), separator: "."))\n\(line.text)\n"
        }
        .joined(separator: "\n")
    }

    static func text(_ transcripts: [Transcript]) -> String {
        transcripts.map { transcript in
            "=== \(transcript.file)\n" + transcript.lines.map { "[\(VideoDetails.format(seconds: $0.start))] \($0.text)" }.joined(separator: "\n")
        }
        .joined(separator: "\n\n") + "\n"
    }
}
