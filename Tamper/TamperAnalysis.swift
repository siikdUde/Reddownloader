import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The ways an image can be examined for editing.
nonisolated enum TamperView: String, CaseIterable, Identifiable, Sendable {
    case errorLevel
    case noise
    case edges

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .errorLevel: "Error Level"
        case .noise: "Noise"
        case .edges: "Edges"
        }
    }

    var explanation: LocalizedStringResource {
        switch self {
        case .errorLevel: "Re-saves the image as JPEG and shows what changed. Areas pasted in or edited after the last save often glow brighter or darker than their surroundings."
        case .noise: "Shows the fine grain left after smoothing. A camera's noise is even across a photo; patches with different grain were often added from elsewhere."
        case .edges: "Traces outlines. Unnaturally sharp or soft borders around one object can mean it was cut out and placed."
        }
    }
}

/// Signals found in an image that suggest editing. None is proof on its own.
nonisolated struct TamperReport: Sendable {
    struct Finding: Identifiable, Sendable {
        enum Level: Sendable {
            case info, caution, warning
        }

        let title: String
        let detail: String
        let level: Level
        var id: String { title }
    }

    struct Histogram: Sendable {
        var red = [Int](repeating: 0, count: 256)
        var green = [Int](repeating: 0, count: 256)
        var blue = [Int](repeating: 0, count: 256)
        var luma = [Int](repeating: 0, count: 256)

        /// The share of empty levels inside the used range. Stretching levels or curves leaves
        /// evenly spaced gaps, like the teeth of a comb.
        var combing: Double {
            guard let first = luma.firstIndex(where: { $0 > 0 }), let last = luma.lastIndex(where: { $0 > 0 }), last - first > 16 else { return 0 }
            let empty = luma[first...last].count { $0 == 0 }
            return Double(empty) / Double(last - first + 1)
        }

        /// The share of pixels at pure black or pure white.
        var clipping: Double {
            let total = max(luma.reduce(0, +), 1)
            return Double(luma[0] + luma[255]) / Double(total)
        }
    }

    let width: Int
    let height: Int
    let histogram: Histogram
    /// How unevenly error levels are spread across the image, as a coefficient of variation of
    /// block averages. Untouched photos usually sit well under 1.
    let errorLevelVariation: Double
    let findings: [Finding]
}

/// Image forensics with Core Image: error level analysis, noise residue, edge maps, and a
/// histogram, all on device.
nonisolated enum TamperAnalysis {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let workingSize = 1600

    /// The image as the chosen view, brightened by `amplification`.
    @concurrent
    static func render(_ file: URL, view: TamperView, amplification: Double) async -> CGImage? {
        guard let original = LocalImageLoader.still(at: file, maxPixelSize: workingSize) else { return nil }
        let input = CIImage(cgImage: original)
        let output: CIImage? = switch view {
        case .errorLevel: errorLevel(of: original, amplification: amplification)
        case .noise: noise(of: input, amplification: amplification)
        case .edges: edges(of: input, amplification: amplification)
        }
        guard let output else { return nil }
        return context.createCGImage(output, from: input.extent)
    }

    @concurrent
    static func report(for file: URL) async -> TamperReport? {
        guard let original = LocalImageLoader.still(at: file, maxPixelSize: workingSize) else { return nil }
        let histogram = histogram(of: original)
        var variation = 0.0
        if let ela = errorLevel(of: original, amplification: 1), let rendered = context.createCGImage(ela, from: ela.extent) {
            variation = blockVariation(of: rendered)
        }

        var findings: [TamperReport.Finding] = []
        let metadata = ImageMetadata.read(file)
        if let software = metadata.software {
            let editors = ["photoshop", "gimp", "lightroom", "snapseed", "picsart", "facetune", "affinity", "pixelmator", "canva", "faceapp", "meitu", "vsco"]
            let isEditor = editors.contains { software.lowercased().contains($0) }
            findings.append(.init(
                title: isEditor ? String(localized: "Saved by an image editor") : String(localized: "Saved by software"),
                detail: software,
                level: isEditor ? .warning : .info
            ))
        }
        if let anomaly = metadata.dateAnomaly {
            findings.append(.init(title: String(localized: anomaly.title), detail: String(localized: "The camera date doesn’t fit the post date."), level: .caution))
        }
        if variation > 1.4 {
            findings.append(.init(title: String(localized: "Uneven error levels"), detail: String(localized: "Some regions compress very differently from the rest (variation \(variation.formatted(.number.precision(.fractionLength(2))))). Look for bright patches in Error Level view."), level: .warning))
        } else if variation > 0 {
            findings.append(.init(title: String(localized: "Even error levels"), detail: String(localized: "Compression looks consistent across the image (variation \(variation.formatted(.number.precision(.fractionLength(2)))))."), level: .info))
        }
        if histogram.combing > 0.2 {
            findings.append(.init(title: String(localized: "Gaps in the histogram"), detail: String(localized: "\(histogram.combing.formatted(.percent.precision(.fractionLength(0)))) of brightness levels are missing, a sign of levels, curves, or contrast edits."), level: .caution))
        }
        if histogram.clipping > 0.08 {
            findings.append(.init(title: String(localized: "Heavy clipping"), detail: String(localized: "\(histogram.clipping.formatted(.percent.precision(.fractionLength(0)))) of pixels are pure black or white: strong contrast, a filter, or a graphic."), level: .info))
        }
        if metadata.device == nil, metadata.captureDate == nil {
            findings.append(.init(title: String(localized: "No camera data"), detail: String(localized: "Normal for images from Reddit and most hosts, which strip it."), level: .info))
        }

        return TamperReport(width: original.width, height: original.height, histogram: histogram, errorLevelVariation: variation, findings: findings)
    }

    // MARK: - Views

    private static func errorLevel(of image: CGImage, amplification: Double) -> CIImage? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let resaved = CIImage(data: data as Data) else { return nil }

        let difference = CIFilter.differenceBlendMode()
        difference.inputImage = CIImage(cgImage: image)
        difference.backgroundImage = resaved
        return amplified(difference.outputImage, by: amplification * 15)
    }

    private static func noise(of image: CIImage, amplification: Double) -> CIImage? {
        let median = CIFilter.median()
        median.inputImage = image
        let difference = CIFilter.differenceBlendMode()
        difference.inputImage = image
        difference.backgroundImage = median.outputImage
        let gray = CIFilter.colorControls()
        gray.inputImage = amplified(difference.outputImage, by: amplification * 8)
        gray.saturation = 0
        return gray.outputImage
    }

    private static func edges(of image: CIImage, amplification: Double) -> CIImage? {
        let edges = CIFilter.edges()
        edges.inputImage = image
        edges.intensity = Float(amplification * 4)
        return edges.outputImage?.cropped(to: image.extent)
    }

    private static func amplified(_ image: CIImage?, by factor: Double) -> CIImage? {
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        let scale = CGFloat(factor)
        matrix.rVector = CIVector(x: scale, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: scale, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: scale, w: 0)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.biasVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        return matrix.outputImage
    }

    // MARK: - Measurements

    /// Draws the image into a small RGBA buffer so its pixels can be read.
    private static func pixels(of image: CGImage, maxSide: Int) -> (data: [UInt8], width: Int, height: Int)? {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let width = max(Int(Double(image.width) * scale), 1)
        let height = max(Int(Double(image.height) * scale), 1)
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (data, width, height) : nil
    }

    private static func histogram(of image: CGImage) -> TamperReport.Histogram {
        var histogram = TamperReport.Histogram()
        // Full resolution up to the working size, so resampling doesn't fill in the gaps.
        guard let (data, width, height) = pixels(of: image, maxSide: workingSize) else { return histogram }
        for index in stride(from: 0, to: width * height * 4, by: 4) {
            let red = Int(data[index]), green = Int(data[index + 1]), blue = Int(data[index + 2])
            histogram.red[red] += 1
            histogram.green[green] += 1
            histogram.blue[blue] += 1
            histogram.luma[min((red * 299 + green * 587 + blue * 114) / 1000, 255)] += 1
        }
        return histogram
    }

    /// The coefficient of variation of average brightness over a 12 × 12 grid of blocks.
    private static func blockVariation(of image: CGImage) -> Double {
        guard let (data, width, height) = pixels(of: image, maxSide: 360) else { return 0 }
        let grid = 12
        var sums = [Double](repeating: 0, count: grid * grid)
        var counts = [Int](repeating: 0, count: grid * grid)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let value = (Double(data[index]) + Double(data[index + 1]) + Double(data[index + 2])) / 3
                let cell = min(y * grid / height, grid - 1) * grid + min(x * grid / width, grid - 1)
                sums[cell] += value
                counts[cell] += 1
            }
        }
        let means = zip(sums, counts).compactMap { $1 > 0 ? $0 / Double($1) : nil }
        guard !means.isEmpty else { return 0 }
        let mean = means.reduce(0, +) / Double(means.count)
        guard mean > 0.5 else { return 0 }
        let variance = means.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(means.count)
        return variance.squareRoot() / mean
    }
}
