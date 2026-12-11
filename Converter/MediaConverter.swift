import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Rewrites saved images as JPEG, HEIC, or PNG copies: optionally smaller, and optionally without
/// any embedded metadata. Originals are never touched.
nonisolated enum MediaConverter {
    struct Result: Sendable {
        let folder: URL
        var converted = 0
        var skipped = 0
        var failed: [URL] = []
        var bytesBefore: Int64 = 0
        var bytesAfter: Int64 = 0

        /// The fraction of space saved, or negative when the copies are larger.
        var savings: Double {
            bytesBefore > 0 ? 1 - Double(bytesAfter) / Double(bytesBefore) : 0
        }
    }

    private enum Outcome: Sendable {
        case converted(before: Int64, after: Int64)
        case skipped
        case failed(URL)
    }

    /// Images that can be converted: anything ImageIO reads, apart from videos.
    static func convertible(_ files: [URL]) -> [URL] {
        files.filter { ImageFingerprint.imageExtensions.contains($0.pathExtension.lowercased()) }
    }

    /// Converts the files a few at a time into a new folder inside `jobFolder`.
    @concurrent
    static func convert(
        _ files: [URL],
        settings: ConversionSettings,
        in jobFolder: URL,
        progress: @escaping @Sendable (Int, Int) async -> Void
    ) async throws -> Result {
        let folder = jobFolder.appending(path: settings.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var result = Result(folder: folder)
        var done = 0
        let width = 4

        try await withThrowingTaskGroup(of: Outcome.self) { group in
            var pending = files.makeIterator()
            func addNext() {
                guard let file = pending.next() else { return }
                group.addTask {
                    try Task.checkCancellation()
                    return convertOne(file, settings: settings, into: folder)
                }
            }
            for _ in 0..<width {
                addNext()
            }
            while let outcome = try await group.next() {
                switch outcome {
                case .converted(let before, let after):
                    result.converted += 1
                    result.bytesBefore += before
                    result.bytesAfter += after
                case .skipped:
                    result.skipped += 1
                case .failed(let file):
                    result.failed.append(file)
                }
                done += 1
                await progress(done, files.count)
                addNext()
            }
        }
        return result
    }

    private static func convertOne(_ file: URL, settings: ConversionSettings, into folder: URL) -> Outcome {
        guard
            let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0
        else { return .failed(file) }

        if CGImageSourceGetCount(source) > 1, !settings.includesAnimated {
            return .skipped
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let longest = max(width, height, 1)
        let target = min(settings.maxDimension ?? longest, longest)

        // The thumbnail path both resizes and bakes in the EXIF orientation, so the copy is upright
        // in viewers that ignore orientation tags.
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return .failed(file)
        }

        let destinationURL = folder.appending(path: file.deletingPathExtension().lastPathComponent + "." + settings.format.fileExtension)
        try? FileManager.default.removeItem(at: destinationURL)
        guard let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, settings.format.type.identifier as CFString, 1, nil) else {
            return .failed(file)
        }

        var output: [CFString: Any] = [:]
        if !settings.stripsMetadata {
            output = properties
            output[kCGImagePropertyPixelWidth] = nil
            output[kCGImagePropertyPixelHeight] = nil
            // The orientation is already applied to the pixels.
            output[kCGImagePropertyOrientation] = 1
            if var tiff = output[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                output[kCGImagePropertyTIFFDictionary] = tiff
            }
        }
        if settings.format.isLossy {
            output[kCGImageDestinationLossyCompressionQuality] = settings.quality
        }

        CGImageDestinationAddImage(destination, image, output as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: destinationURL)
            return .failed(file)
        }
        return .converted(before: size(of: file), after: size(of: destinationURL))
    }

    private static func size(of file: URL) -> Int64 {
        Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
