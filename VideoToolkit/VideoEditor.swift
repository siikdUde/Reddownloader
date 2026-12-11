import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What the Video Toolkit makes from a clip.
nonisolated enum VideoOutput: String, CaseIterable, Identifiable, Sendable {
    case video
    case muted
    case audio
    case gif

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .video: "Video"
        case .muted: "Muted Video"
        case .audio: "Audio Only"
        case .gif: "Animated GIF"
        }
    }

    var systemImage: String {
        switch self {
        case .video: "film"
        case .muted: "speaker.slash"
        case .audio: "waveform"
        case .gif: "photo.stack"
        }
    }

    var fileExtension: String {
        switch self {
        case .video, .muted: "mp4"
        case .audio: "m4a"
        case .gif: "gif"
        }
    }
}

/// The largest size a video is re-encoded at.
nonisolated enum VideoQuality: String, CaseIterable, Identifiable, Sendable {
    case original
    case hd1080
    case hd720
    case sd480

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .original: "Original"
        case .hd1080: "1080p"
        case .hd720: "720p"
        case .sd480: "480p"
        }
    }

    var preset: String {
        switch self {
        case .original: AVAssetExportPresetHighestQuality
        case .hd1080: AVAssetExportPreset1920x1080
        case .hd720: AVAssetExportPreset1280x720
        case .sd480: AVAssetExportPreset640x480
        }
    }
}

/// Settings for an animated GIF.
nonisolated struct GIFSettings: Hashable, Sendable {
    var framesPerSecond = 12.0
    var width = 480
    /// GIFs are large; long ones are capped.
    static let maximumSeconds = 30.0
}

/// Trims, re-encodes, mutes, extracts audio from, and makes GIFs of downloaded videos.
nonisolated enum VideoEditor {
    enum Failure: LocalizedError {
        case cantExport
        case noAudio
        case noVideo

        var errorDescription: String? {
            switch self {
            case .cantExport: String(localized: "This video can’t be exported in that format.")
            case .noAudio: String(localized: "This video has no sound to extract.")
            case .noVideo: String(localized: "This file has no picture.")
            }
        }
    }

    static func outputURL(for file: URL, output: VideoOutput, range: ClosedRange<Double>, in folder: URL) -> URL {
        let stamp = "\(VideoDetails.format(seconds: range.lowerBound))-\(VideoDetails.format(seconds: range.upperBound))".replacing(":", with: ".")
        let suffix = output == .video ? "" : " \(String(localized: output.title).lowercased())"
        return folder.appending(path: "\(file.deletingPathExtension().lastPathComponent) \(stamp)\(suffix).\(output.fileExtension)")
    }

    /// Exports the trimmed range in the chosen form, reporting progress from 0 to 1.
    @concurrent
    static func export(
        _ file: URL,
        range: ClosedRange<Double>,
        output: VideoOutput,
        quality: VideoQuality,
        gif: GIFSettings,
        to destination: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        let asset = AVURLAsset(url: file)
        let timeRange = CMTimeRange(
            start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
            end: CMTime(seconds: range.upperBound, preferredTimescale: 600)
        )

        switch output {
        case .gif:
            try await makeGIF(asset, range: range, settings: gif, to: destination, progress: progress)
        case .audio:
            guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw Failure.noAudio }
            try await runExport(asset, preset: AVAssetExportPresetAppleM4A, fileType: .m4a, timeRange: timeRange, to: destination, progress: progress)
        case .video:
            try await runExport(asset, preset: quality.preset, fileType: .mp4, timeRange: timeRange, to: destination, progress: progress)
        case .muted:
            // A composition holding only the picture, so the export has no sound track.
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
            let composition = AVMutableComposition()
            guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.cantExport }
            try track.insertTimeRange(timeRange, of: source, at: .zero)
            track.preferredTransform = try await source.load(.preferredTransform)
            try await runExport(composition, preset: quality.preset, fileType: .mp4, timeRange: nil, to: destination, progress: progress)
        }
    }

    private static func runExport(
        _ asset: AVAsset,
        preset: String,
        fileType: AVFileType,
        timeRange: CMTimeRange?,
        to destination: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw Failure.cantExport }
        if let timeRange {
            session.timeRange = timeRange
        }
        session.shouldOptimizeForNetworkUse = true
        let monitor = Task {
            for await state in session.states(updateInterval: 0.2) {
                if case .exporting(let exportProgress) = state {
                    await progress(exportProgress.fractionCompleted)
                }
            }
        }
        defer { monitor.cancel() }
        try await session.export(to: destination, as: fileType)
        await progress(1)
    }

    /// Samples frames at the chosen rate and writes them as a looping GIF.
    private static func makeGIF(
        _ asset: AVAsset,
        range: ClosedRange<Double>,
        settings: GIFSettings,
        to destination: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws {
        let end = min(range.upperBound, range.lowerBound + GIFSettings.maximumSeconds)
        let step = 1 / max(settings.framesPerSecond, 1)
        let times = stride(from: range.lowerBound, to: end, by: step).map { CMTime(seconds: $0, preferredTimescale: 600) }
        guard !times.isEmpty else { throw Failure.noVideo }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: settings.width, height: settings.width * 4)
        let tolerance = CMTime(seconds: step / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var frames: [CGImage] = []
        for (index, time) in times.enumerated() {
            try Task.checkCancellation()
            if let frame = try? await generator.image(at: time).image {
                frames.append(frame)
            }
            await progress(Double(index + 1) / Double(times.count) * 0.9)
        }
        try writeGIF(frames, delay: step, to: destination)
        await progress(1)
    }

    /// Writes frames as an endlessly looping GIF.
    static func writeGIF(_ frames: [CGImage], delay: Double, to destination: URL) throws {
        guard !frames.isEmpty,
              let target = CGImageDestinationCreateWithURL(destination as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
        else { throw Failure.cantExport }
        let fileProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(target, fileProperties)
        let frameProperties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay, kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
        for frame in frames {
            CGImageDestinationAddImage(target, frame, frameProperties)
        }
        guard CGImageDestinationFinalize(target) else { throw Failure.cantExport }
    }
}
