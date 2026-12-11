import AVFoundation
import Foundation

/// Downloads Reddit-hosted videos, which v.redd.it serves as separate video and audio streams,
/// and joins them into one MP4.
nonisolated enum RedditVideo {
    /// Saves the video with ID `id` to `destination`, merging its audio track if it has one.
    /// Runs off the main actor, since exporting waits on AVFoundation's own queues.
    @concurrent static func download(id: String, to destination: URL, fetch: @Sendable (URL) async throws -> Data) async throws {
        let base = URL(string: "https://v.redd.it/\(id)/")!
        let playlist = try await fetch(base.appending(path: "DASHPlaylist.mpd"))
        let (videoName, audioName) = streams(inPlaylist: String(decoding: playlist, as: UTF8.self))
        guard let videoName else { throw DownloadError.noVideoStream }

        let workFolder = FileManager.default.temporaryDirectory.appending(path: "reddit-video-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workFolder) }

        let videoFile = workFolder.appending(path: "video.mp4")
        try await fetch(base.appending(path: videoName)).write(to: videoFile)

        // Silent videos have no audio stream, and old ones sometimes list one that's gone.
        var audioFile: URL?
        if let audioName, let audio = try? await fetch(base.appending(path: audioName)) {
            let file = workFolder.appending(path: "audio.mp4")
            try audio.write(to: file)
            audioFile = file
        }

        try? FileManager.default.removeItem(at: destination)
        if let audioFile {
            try await merge(video: videoFile, audio: audioFile, to: destination)
        } else {
            try FileManager.default.moveItem(at: videoFile, to: destination)
        }
    }

    /// Picks the tallest video stream and the best audio stream from a DASH playlist.
    static func streams(inPlaylist xml: String) -> (video: String?, audio: String?) {
        var videos: [(height: Int, name: String)] = []
        var audios: [String] = []

        for match in xml.matches(of: /<BaseURL>([^<]+)<\/BaseURL>/) {
            let name = String(match.1).trimmingCharacters(in: .whitespaces)
            if name.localizedCaseInsensitiveContains("audio") {
                audios.append(name)
            } else if let height = name.firstMatch(of: /(?:DASH|CMAF)_(\d+)/).flatMap({ Int($0.1) }) {
                videos.append((height, name))
            }
        }

        // Streams are named like `CMAF_720.mp4` and `CMAF_AUDIO_128.mp4`, or `DASH_…` on older
        // videos, some of which have a bare `DASH_audio.mp4`; prefer the highest bitrate.
        let audio = audios.max { bitrate($0) < bitrate($1) }
        return (videos.max { $0.height < $1.height }?.name, audio)
    }

    private static func bitrate(_ name: String) -> Int {
        name.firstMatch(of: /(\d+)/).flatMap { Int($0.1) } ?? 0
    }

    /// Copies both tracks into one MP4 without re-encoding.
    private static func merge(video: URL, audio: URL, to destination: URL) async throws {
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        let composition = AVMutableComposition()

        let duration = try await videoAsset.load(.duration)
        if let track = try await videoAsset.loadTracks(withMediaType: .video).first,
           let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try target.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: .zero)
            target.preferredTransform = try await track.load(.preferredTransform)
        }
        if let track = try await audioAsset.loadTracks(withMediaType: .audio).first,
           let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let audioDuration = try await audioAsset.load(.duration)
            try target.insertTimeRange(CMTimeRange(start: .zero, duration: min(duration, audioDuration)), of: track, at: .zero)
        }

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw DownloadError.videoMergeFailed
        }
        try await export.export(to: destination, as: .mp4)
    }
}
