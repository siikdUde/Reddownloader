import AVFoundation
import CoreGraphics
import CoreText
import Foundation

/// Renders downloaded images into an MP4 slideshow: each picture slowly zooms and drifts (the
/// "Ken Burns" effect), cross-fades into the next, and can carry a caption with its title,
/// community, and date.
nonisolated enum SlideshowRenderer {
    struct Slide: Sendable {
        let file: URL
        let title: String
        let detail: String
    }

    struct Settings: Sendable {
        var width = 1920
        var height = 1080
        var framesPerSecond: Int32 = 30
        var secondsPerSlide = 3.5
        var transitionSeconds = 0.8
        var showsCaptions = true
    }

    enum RenderError: LocalizedError {
        case noImages
        case writerFailed(String)

        var errorDescription: String? {
            switch self {
            case .noImages: String(localized: "There are no downloaded images to put in a slideshow.")
            case .writerFailed(let reason): String(localized: "The video couldn’t be written: \(reason)")
            }
        }
    }

    @concurrent
    static func render(_ slides: [Slide], settings: Settings, to output: URL, progress: @Sendable (Double) async -> Void) async throws {
        let slides = slides.filter { !LocalImageLoader.isVideo($0.file) }
        guard !slides.isEmpty else { throw RenderError.noImages }
        try? FileManager.default.removeItem(at: output)

        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: settings.width,
            AVVideoHeightKey: settings.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000]
        ])
        guard writer.canAdd(input) else { throw RenderError.writerFailed("input") }
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        do {
            try writer.start()
        } catch {
            throw RenderError.writerFailed(error.localizedDescription)
        }
        writer.startSession(atSourceTime: .zero)

        let fps = Double(settings.framesPerSecond)
        let framesPerSlide = Int(settings.secondsPerSlide * fps)
        let transitionFrames = Int(settings.transitionSeconds * fps)
        let totalFrames = framesPerSlide * slides.count
        let longest = max(settings.width, settings.height) + 400

        // Only the current and next pictures are kept decoded.
        var images: [Int: CGImage] = [:]
        func image(_ index: Int) -> CGImage? {
            if let cached = images[index] { return cached }
            guard slides.indices.contains(index) else { return nil }
            let loaded = LocalImageLoader.still(at: slides[index].file, maxPixelSize: longest)
            images[index] = loaded
            return loaded
        }

        for frame in 0..<totalFrames {
            try Task.checkCancellation()

            let index = frame / framesPerSlide
            let local = frame % framesPerSlide
            images = images.filter { $0.key >= index - 1 && $0.key <= index + 1 }

            var created: CVPixelBuffer?
            CVPixelBufferCreate(nil, settings.width, settings.height, kCVPixelFormatType_32ARGB, [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary, &created)
            guard let buffer = created else { throw RenderError.writerFailed("buffer") }

            CVPixelBufferLockBaseAddress(buffer, [])
            if let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: settings.width, height: settings.height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            ) {
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: settings.width, height: settings.height))

                let progressInSlide = Double(local) / Double(framesPerSlide)
                if let current = image(index) {
                    draw(current, in: context, settings: settings, progress: progressInSlide, slide: index, alpha: 1)
                }
                // The last moments of each slide fade into the next picture.
                let fadeStart = framesPerSlide - transitionFrames
                if local >= fadeStart, index + 1 < slides.count, let next = image(index + 1) {
                    let alpha = Double(local - fadeStart) / Double(max(transitionFrames, 1))
                    draw(next, in: context, settings: settings, progress: 0, slide: index + 1, alpha: alpha)
                }
                if settings.showsCaptions {
                    let fade = min(1, min(Double(local) / 12, Double(framesPerSlide - local) / 12))
                    drawCaption(slides[index], in: context, settings: settings, alpha: max(0, fade))
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])

            // Waits until the encoder is ready, then hands over the finished frame.
            do {
                try await receiver.append(CVReadOnlyPixelBuffer(unsafeBuffer: buffer), with: CMTime(value: CMTimeValue(frame), timescale: settings.framesPerSecond))
            } catch {
                throw RenderError.writerFailed(writer.error?.localizedDescription ?? error.localizedDescription)
            }
            if frame % 15 == 0 {
                await progress(Double(frame) / Double(totalFrames))
            }
        }

        receiver.finish()
        await writer.finishWriting()
        if writer.status != .completed {
            throw RenderError.writerFailed(writer.error?.localizedDescription ?? "finish")
        }
        await progress(1)
    }

    /// Draws a picture filling the frame, zooming in slowly and drifting in a direction that
    /// changes from slide to slide.
    private static func draw(_ image: CGImage, in context: CGContext, settings: Settings, progress: Double, slide: Int, alpha: Double) {
        let canvas = CGSize(width: settings.width, height: settings.height)
        let fill = max(canvas.width / Double(image.width), canvas.height / Double(image.height))
        let zoom = 1.04 + 0.12 * progress
        let size = CGSize(width: Double(image.width) * fill * zoom, height: Double(image.height) * fill * zoom)
        let directions: [(Double, Double)] = [(1, 0.5), (-1, -0.5), (0.5, 1), (-0.5, -1)]
        let (dx, dy) = directions[slide % directions.count]
        let spareX = size.width - canvas.width
        let spareY = size.height - canvas.height
        let origin = CGPoint(
            x: -spareX / 2 + dx * spareX * 0.4 * (progress - 0.5),
            y: -spareY / 2 + dy * spareY * 0.4 * (progress - 0.5)
        )
        context.saveGState()
        context.setAlpha(alpha)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: origin, size: size))
        context.restoreGState()
    }

    /// A soft dark band along the bottom with the post's title and details.
    private static func drawCaption(_ slide: Slide, in context: CGContext, settings: Settings, alpha: Double) {
        let height = Double(settings.height)
        context.saveGState()
        context.setAlpha(alpha)
        let colors = [CGColor(gray: 0, alpha: 0.75), CGColor(gray: 0, alpha: 0)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height * 0.3), options: [])
        }
        drawText(slide.title, at: CGPoint(x: 80, y: 120), size: 54, font: .emphasizedSystem, in: context, maxWidth: Double(settings.width) - 160)
        drawText(slide.detail, at: CGPoint(x: 80, y: 70), size: 34, font: .system, in: context, maxWidth: Double(settings.width) - 160, gray: 0.8)
        context.restoreGState()
    }

    private static func drawText(_ text: String, at point: CGPoint, size: Double, font kind: CTFontUIFontType, in context: CGContext, maxWidth: Double, gray: Double = 1) {
        guard !text.isEmpty, let font = CTFontCreateUIFontForLanguage(kind, size, nil) else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)
        ]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        if CTLineGetTypographicBounds(line, nil, nil, nil) > maxWidth {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            line = CTLineCreateTruncatedLine(line, maxWidth, .end, ellipsis) ?? line
        }
        context.textPosition = point
        CTLineDraw(line, context)
    }
}
