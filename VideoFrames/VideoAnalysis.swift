import AVFoundation
import CoreGraphics
import CoreLocation
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One still pulled from a video.
nonisolated struct VideoFrame: Identifiable, Sendable {
    let id: Int
    /// Seconds from the start.
    let time: Double
    let image: CGImage

    var timestamp: String {
        VideoDetails.format(seconds: time)
    }
}

/// What a video file says about itself: length, picture size, frame rate, and the recording
/// device, date, and place that phones write into QuickTime metadata.
nonisolated struct VideoDetails: Sendable {
    var duration: Double = 0
    var width = 0
    var height = 0
    var frameRate: Float = 0
    var creationDate: Date?
    var make: String?
    var model: String?
    var software: String?
    var latitude: Double?
    var longitude: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var device: String? {
        [make, model].compactMap(\.self).joined(separator: " ").nilIfEmpty
    }

    /// "1:05:09" or "4:07".
    static func format(seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let remainder = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%d:%02d", minutes, remainder)
    }
}

/// Reads video details, pulls evenly spaced frames, and lays them out as a contact sheet.
nonisolated enum VideoAnalysis {
    @concurrent
    static func details(of file: URL) async -> VideoDetails {
        let asset = AVURLAsset(url: file)
        var details = VideoDetails()
        if let duration = try? await asset.load(.duration) {
            details.duration = duration.seconds.isFinite ? duration.seconds : 0
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, transform, rate) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate) {
            // Portrait phone videos are stored sideways with a rotation.
            let rotated = size.applying(transform)
            details.width = Int(abs(rotated.width))
            details.height = Int(abs(rotated.height))
            details.frameRate = rate
        }

        let metadata = (try? await asset.load(.metadata)) ?? []
        details.make = await string(.quickTimeMetadataMake, in: metadata)
        details.model = await string(.quickTimeMetadataModel, in: metadata)
        details.software = await string(.quickTimeMetadataSoftware, in: metadata)
        if let created = try? await asset.load(.creationDate), let date = try? await created.load(.dateValue) {
            details.creationDate = date
        }
        if let location = await string(.quickTimeMetadataLocationISO6709, in: metadata) {
            (details.latitude, details.longitude) = parseISO6709(location)
        }
        return details
    }

    /// `count` frames spread evenly through the video, skipping the very start and end, which
    /// are often black.
    @concurrent
    static func frames(of file: URL, count: Int, maxPixelSize: Int = 960, duration: Double) async -> [VideoFrame] {
        guard duration > 0, count > 0 else { return [] }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)

        let step = duration / Double(count)
        var frames: [VideoFrame] = []
        for index in 0..<count {
            if Task.isCancelled { break }
            let seconds = step * (Double(index) + 0.5)
            if let (image, actual) = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) {
                frames.append(VideoFrame(id: index, time: actual.seconds.isFinite ? actual.seconds : seconds, image: image))
            }
        }
        return frames
    }

    // MARK: - Saving

    /// Writes each frame as a JPEG named by its position and timestamp.
    @concurrent
    static func save(_ frames: [VideoFrame], named baseName: String, in folder: URL) async throws -> URL {
        let directory = folder.appending(path: baseName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for frame in frames {
            let stamp = frame.timestamp.replacing(":", with: "-")
            let file = directory.appending(path: String(format: "frame_%03d_%@.jpg", frame.id + 1, stamp))
            try writeJPEG(frame.image, to: file)
        }
        return directory
    }

    @concurrent
    static func saveContactSheet(_ frames: [VideoFrame], title: String, subtitle: String, to file: URL) async throws {
        guard let sheet = contactSheet(frames, title: title, subtitle: subtitle) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeJPEG(sheet, to: file)
    }

    static func writeJPEG(_ image: CGImage, to file: URL, quality: Double = 0.9) throws {
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// A grid of the frames with their timestamps, under a header naming the video.
    static func contactSheet(_ frames: [VideoFrame], title: String, subtitle: String) -> CGImage? {
        guard let first = frames.first else { return nil }
        let columns = frames.count <= 9 ? 3 : 4
        let rows = (frames.count + columns - 1) / columns
        let cellWidth = 480.0
        let aspect = Double(first.image.height) / Double(max(first.image.width, 1))
        let cellHeight = (cellWidth * aspect).rounded()
        let gap = 12.0
        let header = 96.0
        let width = Double(columns) * cellWidth + Double(columns + 1) * gap
        let height = header + Double(rows) * cellHeight + Double(rows + 1) * gap

        guard let context = CGContext(
            data: nil,
            width: Int(width),
            height: Int(height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        context.setFillColor(CGColor(gray: 0.08, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Core Graphics counts up from the bottom; the header sits at the top.
        draw(title, size: 30, bold: true, color: CGColor(gray: 1, alpha: 1), at: CGPoint(x: gap + 4, y: height - 46), in: context)
        draw(subtitle, size: 20, bold: false, color: CGColor(gray: 0.7, alpha: 1), at: CGPoint(x: gap + 4, y: height - 80), in: context)

        for (index, frame) in frames.enumerated() {
            let column = index % columns
            let row = index / columns
            let x = gap + Double(column) * (cellWidth + gap)
            let y = height - header - Double(row + 1) * (cellHeight + gap)
            let cell = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)

            // Frames with a different shape are fitted inside the cell.
            let frameAspect = Double(frame.image.height) / Double(max(frame.image.width, 1))
            var drawRect = cell
            if frameAspect > aspect {
                drawRect.size.width = cellHeight / frameAspect
                drawRect.origin.x += (cellWidth - drawRect.width) / 2
            } else {
                drawRect.size.height = cellWidth * frameAspect
                drawRect.origin.y += (cellHeight - drawRect.height) / 2
            }
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(cell)
            context.draw(frame.image, in: drawRect)

            let badge = CGRect(x: cell.minX + 8, y: cell.minY + 8, width: 92, height: 30)
            context.setFillColor(CGColor(gray: 0, alpha: 0.65))
            context.addPath(CGPath(roundedRect: badge, cornerWidth: 6, cornerHeight: 6, transform: nil))
            context.fillPath()
            draw(frame.timestamp, size: 18, bold: true, color: CGColor(gray: 1, alpha: 1), at: CGPoint(x: badge.minX + 10, y: badge.minY + 9), in: context)
        }
        return context.makeImage()
    }

    // MARK: - Helpers

    private static func draw(_ text: String, size: Double, bold: Bool, color: CGColor, at point: CGPoint, in context: CGContext) {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = point
        CTLineDraw(line, context)
    }

    private static func string(_ identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]) async -> String? {
        guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else { return nil }
        let value = try? await item.load(.stringValue)
        return value?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    /// ISO 6709 locations look like "+37.3349-122.0090+010.000/".
    static func parseISO6709(_ string: String) -> (Double?, Double?) {
        let numbers = string.matches(of: /[+-]\d+(?:\.\d+)?/).compactMap { Double($0.output) }
        guard numbers.count >= 2, numbers[0] != 0 || numbers[1] != 0 else { return (nil, nil) }
        return (numbers[0], numbers[1])
    }
}

nonisolated private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
