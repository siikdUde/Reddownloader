import CoreGraphics
import Foundation
import ImageIO

/// A 64-bit "difference hash" of an image: shrink it to 9×8 grey pixels and record whether each
/// pixel is brighter than the one to its right. Resized, recompressed, or lightly edited copies
/// of an image get nearly the same hash, so a small Hamming distance means "same picture".
nonisolated struct ImageFingerprint: Hashable, Sendable {
    let file: URL
    let hash: UInt64
    let bytes: Int64

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "heic", "bmp", "tiff"]

    func distance(to other: ImageFingerprint) -> Int {
        (hash ^ other.hash).nonzeroBitCount
    }

    /// Fingerprints every image in `folder`, reporting how many are done as it goes.
    @concurrent
    static func scan(folder: URL, progress: @Sendable (Int, Int) async -> Void) async -> [ImageFingerprint] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) }
        var results: [ImageFingerprint] = []
        for (index, file) in files.enumerated() {
            if Task.isCancelled { break }
            if let hash = differenceHash(of: file) {
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                results.append(ImageFingerprint(file: file, hash: hash, bytes: Int64(size)))
            }
            if index % 10 == 0 || index == files.count - 1 {
                await progress(index + 1, files.count)
            }
        }
        return results
    }

    static func differenceHash(of file: URL) -> UInt64? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }

        var hash: UInt64 = 0
        for row in 0..<height {
            for column in 0..<(width - 1) {
                hash <<= 1
                if pixels[row * width + column] > pixels[row * width + column + 1] {
                    hash |= 1
                }
            }
        }
        return hash
    }
}
