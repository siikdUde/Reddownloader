import CoreGraphics
import Foundation
import Vision

/// Everything the Visual Lab learns about one downloaded image, on device: a visual fingerprint
/// for finding look-alikes, its color palette, what's in it, and how many faces it shows.
nonisolated struct VisualRecord: Identifiable, Sendable {
    let file: URL
    let featurePrint: FeaturePrintObservation?
    let palette: [PaletteColor]
    let labels: [String]
    let faceCount: Int
    let width: Int
    let height: Int
    let modified: Date?

    var id: URL { file }

    var families: Set<ColorFamily> {
        Set(palette.filter { $0.weight > 0.12 }.map(\.family))
    }

    /// How varied the palette is, from 0 (one color) to 1 (very colorful).
    var colorfulness: Double {
        palette.reduce(0) { $0 + $1.hsb.saturation * $1.weight }
    }

    var brightness: Double {
        palette.reduce(0) { $0 + $1.hsb.brightness * $1.weight }
    }

    func distance(to other: VisualRecord) -> Double? {
        guard let featurePrint, let otherPrint = other.featurePrint else { return nil }
        return try? featurePrint.distance(to: otherPrint)
    }

    /// Analyzes every image in `folder`, a few at a time, reporting progress as it goes.
    @concurrent
    static func analyzeFolder(_ folder: URL, progress: @Sendable @escaping (Int, Int) async -> Void) async -> [VisualRecord] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { ImageFingerprint.imageExtensions.contains($0.pathExtension.lowercased()) && $0.pathExtension.lowercased() != "gif" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }

        return await withTaskGroup(of: VisualRecord?.self) { group in
            var records: [VisualRecord] = []
            var pending = files.makeIterator()
            var finished = 0
            for _ in 0..<4 {
                guard let file = pending.next() else { break }
                group.addTask { await analyze(file) }
            }
            while let record = await group.next() {
                finished += 1
                if let record { records.append(record) }
                if finished % 5 == 0 || finished == files.count {
                    await progress(finished, files.count)
                }
                if !Task.isCancelled, let file = pending.next() {
                    group.addTask { await analyze(file) }
                }
            }
            return records.sorted { $0.file.lastPathComponent > $1.file.lastPathComponent }
        }
    }

    static func analyze(_ file: URL) async -> VisualRecord? {
        // A medium-sized decode is plenty for every request and much faster than the full image.
        guard let image = LocalImageLoader.still(at: file, maxPixelSize: 512) else { return nil }

        let featurePrint = try? await GenerateImageFeaturePrintRequest().perform(on: image)
        let labels = (try? await ClassifyImageRequest().perform(on: image))?
            .filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }
            .sorted { $0.confidence > $1.confidence }
            .prefix(6)
            .map { $0.identifier.replacing("_", with: " ") } ?? []
        let faces = (try? await DetectFaceRectanglesRequest().perform(on: image))?.count ?? 0
        let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate

        let (width, height) = pixelSize(of: file) ?? (image.width, image.height)
        return VisualRecord(
            file: file,
            featurePrint: featurePrint,
            palette: palette(of: image),
            labels: labels,
            faceCount: faces,
            width: width,
            height: height,
            modified: modified
        )
    }

    /// The image's main colors: pixels are grouped into coarse color buckets, and the five
    /// biggest buckets become the palette.
    static func palette(of image: CGImage) -> [PaletteColor] {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return [] }

        var buckets: [Int: (red: Int, green: Int, blue: Int, count: Int)] = [:]
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = Int(pixels[index]), green = Int(pixels[index + 1]), blue = Int(pixels[index + 2])
            let key = (red >> 5) << 6 | (green >> 5) << 3 | (blue >> 5)
            let bucket = buckets[key] ?? (0, 0, 0, 0)
            buckets[key] = (bucket.red + red, bucket.green + green, bucket.blue + blue, bucket.count + 1)
        }
        let total = Double(side * side)
        return buckets.values
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { bucket in
                PaletteColor(
                    red: Double(bucket.red) / Double(bucket.count) / 255,
                    green: Double(bucket.green) / Double(bucket.count) / 255,
                    blue: Double(bucket.blue) / Double(bucket.count) / 255,
                    weight: Double(bucket.count) / total
                )
            }
    }

    private static func pixelSize(of file: URL) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }
}
