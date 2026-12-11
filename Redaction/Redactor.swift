import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

/// An area of an image to hide, in unit coordinates with the origin at the top left.
nonisolated struct RedactionRegion: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case face
        case text
        case manual
    }

    var id = UUID()
    var rect: CGRect
    var source: Source
}

/// How redacted areas are hidden.
nonisolated enum RedactionStyle: String, CaseIterable, Identifiable, Sendable {
    case pixelate
    case blur
    case blackBox

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .pixelate: "Pixelate"
        case .blur: "Blur"
        case .blackBox: "Black Box"
        }
    }
}

/// Finds faces and text to hide, and renders redacted copies. Everything runs on device, and the
/// copies are written without any of the original's metadata.
nonisolated enum Redactor {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The image upright and no larger than `maxPixelSize`, the same pixels detection and
    /// rendering both work from, so regions always line up.
    static func load(_ file: URL, maxPixelSize: Int = 4096) -> CGImage? {
        LocalImageLoader.still(at: file, maxPixelSize: maxPixelSize)
    }

    @concurrent
    static func detect(in image: CGImage, faces: Bool, text: Bool) async -> [RedactionRegion] {
        var regions: [RedactionRegion] = []
        if faces, let observations = try? await DetectFaceRectanglesRequest().perform(on: image) {
            // Faces are padded so hairlines and jaws are covered too.
            regions += observations.map { RedactionRegion(rect: topLeft($0.boundingBox.cgRect).insetBy(dx: -0.25, dy: -0.25, relative: true), source: .face) }
        }
        if text {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            if let observations = try? await request.perform(on: image) {
                regions += observations.map { RedactionRegion(rect: topLeft($0.boundingBox.cgRect).insetBy(dx: -0.05, dy: -0.15, relative: true), source: .text) }
            }
        }
        return regions.map { region in
            var clamped = region
            clamped.rect = region.rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            return clamped
        }
        .filter { !$0.rect.isNull && $0.rect.width > 0 && $0.rect.height > 0 }
    }

    /// The image with every region hidden.
    @concurrent
    static func render(_ image: CGImage, regions: [RedactionRegion], style: RedactionStyle, strength: Double) async -> CGImage? {
        let input = CIImage(cgImage: image)
        let extent = input.extent
        var output = input

        let effect: CIImage
        switch style {
        case .pixelate:
            let pixellate = CIFilter.pixellate()
            pixellate.inputImage = input.clampedToExtent()
            pixellate.scale = Float(max(extent.width, extent.height) / 100 * strength)
            pixellate.center = CGPoint(x: extent.midX, y: extent.midY)
            effect = pixellate.outputImage ?? input
        case .blur:
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = input.clampedToExtent()
            blur.radius = Float(max(extent.width, extent.height) / 80 * strength)
            effect = blur.outputImage ?? input
        case .blackBox:
            effect = CIImage(color: .black)
        }

        for region in regions {
            // Core Image counts up from the bottom.
            let rect = CGRect(
                x: region.rect.minX * extent.width,
                y: (1 - region.rect.maxY) * extent.height,
                width: region.rect.width * extent.width,
                height: region.rect.height * extent.height
            ).integral
            output = effect.cropped(to: rect).composited(over: output)
        }
        return context.createCGImage(output.cropped(to: extent), from: extent)
    }

    /// Redacts every face in each file and writes the copies to `folder`. Returns how many
    /// images had faces.
    @concurrent
    static func redactFaces(in files: [URL], style: RedactionStyle, strength: Double, to folder: URL, progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> Int {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var redacted = 0
        for (offset, file) in files.enumerated() {
            try Task.checkCancellation()
            if let image = load(file) {
                let regions = await detect(in: image, faces: true, text: false)
                if !regions.isEmpty, let output = await render(image, regions: regions, style: style, strength: strength) {
                    try VideoAnalysis.writeJPEG(output, to: outputURL(for: file, in: folder))
                    redacted += 1
                }
            }
            await progress(offset + 1, files.count)
        }
        return redacted
    }

    static func outputURL(for file: URL, in folder: URL) -> URL {
        folder.appending(path: file.deletingPathExtension().lastPathComponent + " redacted.jpg")
    }

    /// Vision's boxes start at the bottom left.
    private static func topLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }
}

nonisolated private extension CGRect {
    /// Grows or shrinks by a fraction of the rectangle's own size; negative values grow it.
    func insetBy(dx: Double, dy: Double, relative: Bool) -> CGRect {
        insetBy(dx: width * dx, dy: height * dy)
    }
}
