import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How pictures are arranged in a collage.
nonisolated enum CollageLayout: String, CaseIterable, Identifiable, Sendable {
    case grid
    case mosaic
    case filmstrip
    case storyboard

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .grid: "Grid"
        case .mosaic: "Mosaic"
        case .filmstrip: "Filmstrip"
        case .storyboard: "Storyboard"
        }
    }

    var systemImage: String {
        switch self {
        case .grid: "square.grid.3x3"
        case .mosaic: "rectangle.3.group"
        case .filmstrip: "film"
        case .storyboard: "rectangle.split.3x3"
        }
    }
}

nonisolated enum CollageBackground: String, CaseIterable, Identifiable, Sendable {
    case black, white, graphite

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .black: "Black"
        case .white: "White"
        case .graphite: "Graphite"
        }
    }

    var gray: Double {
        switch self {
        case .black: 0
        case .white: 1
        case .graphite: 0.16
        }
    }
}

nonisolated struct CollageSettings: Hashable, Sendable {
    var layout = CollageLayout.grid
    var width = 2400
    var spacing = 12.0
    var cornerRadius = 10.0
    var background = CollageBackground.graphite
    /// Titles and dates under each picture in storyboards.
    var showsCaptions = true
}

/// One picture and its caption.
nonisolated struct CollageItem: Sendable {
    let image: CGImage
    let title: String
    let detail: String

    var aspect: Double {
        Double(image.width) / Double(max(image.height, 1))
    }
}

/// Lays out pictures and draws them into one image, or into a multi-page PDF storyboard.
nonisolated enum CollageRenderer {
    /// Where each picture goes, in a canvas of the returned size, with the origin at the top left.
    static func frames(for items: [CollageItem], settings: CollageSettings) -> (size: CGSize, cells: [CGRect], captionHeight: Double) {
        let width = Double(settings.width)
        let gap = settings.spacing
        let count = items.count
        guard count > 0 else { return (CGSize(width: width, height: width / 2), [], 0) }

        switch settings.layout {
        case .grid:
            let columns = Int(Double(count).squareRoot().rounded(.up))
            let rows = (count + columns - 1) / columns
            let side = (width - gap * Double(columns + 1)) / Double(columns)
            let cells = (0..<count).map { index in
                CGRect(x: gap + Double(index % columns) * (side + gap), y: gap + Double(index / columns) * (side + gap), width: side, height: side)
            }
            return (CGSize(width: width, height: gap + Double(rows) * (side + gap)), cells, 0)

        case .mosaic:
            // Justified rows: fill each row until it would be shorter than the target height,
            // then scale the row to the exact width.
            let target = width / 3.2
            var cells: [CGRect] = []
            var y = gap
            var row: [Int] = []
            func place(_ indices: [Int], stretch: Bool) {
                let aspects = indices.map { items[$0].aspect }
                let available = width - gap * Double(indices.count + 1)
                var height = available / aspects.reduce(0, +)
                if !stretch { height = min(height, target) }
                var x = gap
                for (offset, _) in indices.enumerated() {
                    let cellWidth = aspects[offset] * height
                    cells.append(CGRect(x: x, y: y, width: cellWidth, height: height))
                    x += cellWidth + gap
                }
                y += height + gap
            }
            for index in 0..<count {
                row.append(index)
                let aspects = row.map { items[$0].aspect }.reduce(0, +)
                let height = (width - gap * Double(row.count + 1)) / aspects
                if height <= target {
                    place(row, stretch: true)
                    row = []
                }
            }
            if !row.isEmpty {
                place(row, stretch: false)
            }
            return (CGSize(width: width, height: y), cells, 0)

        case .filmstrip:
            // One row at a fixed height; the canvas grows as wide as it needs.
            let height = width / 4
            var x = gap
            let cells = items.map { item in
                defer { x += item.aspect * height + gap }
                return CGRect(x: x, y: gap, width: item.aspect * height, height: height)
            }
            return (CGSize(width: x, height: height + gap * 2), cells, 0)

        case .storyboard:
            let columns = count <= 4 ? 2 : 3
            let rows = (count + columns - 1) / columns
            let cellWidth = (width - gap * Double(columns + 1)) / Double(columns)
            let cellHeight = cellWidth * 9 / 16
            let caption = settings.showsCaptions ? max(cellWidth * 0.14, 44) : 0
            let cells = (0..<count).map { index in
                CGRect(
                    x: gap + Double(index % columns) * (cellWidth + gap),
                    y: gap + Double(index / columns) * (cellHeight + caption + gap),
                    width: cellWidth,
                    height: cellHeight
                )
            }
            return (CGSize(width: width, height: gap + Double(rows) * (cellHeight + caption + gap)), cells, caption)
        }
    }

    static func render(_ items: [CollageItem], settings: CollageSettings) -> CGImage? {
        let layout = frames(for: items, settings: settings)
        let width = Int(layout.size.width.rounded())
        let height = Int(layout.size.height.rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        draw(items, layout: layout, settings: settings, in: context, height: Double(height))
        return context.makeImage()
    }

    private static func draw(_ items: [CollageItem], layout: (size: CGSize, cells: [CGRect], captionHeight: Double), settings: CollageSettings, in context: CGContext, height: Double) {
        context.setFillColor(CGColor(gray: settings.background.gray, alpha: 1))
        context.fill(CGRect(origin: .zero, size: layout.size))
        let textGray = settings.background.gray > 0.5 ? 0.1 : 0.95

        for (item, cell) in zip(items, layout.cells) {
            // Flip from top-left layout to Core Graphics' bottom-left origin.
            let rect = CGRect(x: cell.minX, y: height - cell.maxY, width: cell.width, height: cell.height)
            context.saveGState()
            context.addPath(CGPath(roundedRect: rect, cornerWidth: min(settings.cornerRadius, rect.width / 2), cornerHeight: min(settings.cornerRadius, rect.height / 2), transform: nil))
            context.clip()
            context.interpolationQuality = .high
            context.draw(item.image, in: aspectFill(item.aspect, in: rect))
            context.restoreGState()

            if layout.captionHeight > 0 {
                let size = layout.captionHeight * 0.32
                drawText(item.title, size: size, bold: true, gray: textGray, at: CGPoint(x: rect.minX + 2, y: rect.minY - size * 1.3), maxWidth: rect.width, in: context)
                drawText(item.detail, size: size * 0.8, bold: false, gray: textGray * 0.7 + 0.15, at: CGPoint(x: rect.minX + 2, y: rect.minY - size * 2.6), maxWidth: rect.width, in: context)
            }
        }
    }

    private static func aspectFill(_ aspect: Double, in rect: CGRect) -> CGRect {
        let rectAspect = rect.width / max(rect.height, 1)
        if aspect > rectAspect {
            let width = rect.height * aspect
            return CGRect(x: rect.midX - width / 2, y: rect.minY, width: width, height: rect.height)
        }
        let height = rect.width / max(aspect, 0.01)
        return CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
    }

    private static func drawText(_ text: String, size: Double, bold: Bool, gray: Double, at point: CGPoint, maxWidth: Double, in context: CGContext) {
        guard !text.isEmpty else { return }
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)
        ]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        // Long titles end in an ellipsis rather than running into the next cell.
        let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        if let truncated = CTLineCreateTruncatedLine(line, maxWidth, .end, ellipsis) {
            line = truncated
        }
        context.textPosition = point
        CTLineDraw(line, context)
    }

    // MARK: - Files

    static func write(_ image: CGImage, as type: UTType, to file: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// A PDF with six storyboard panels per landscape page.
    @concurrent
    static func writePDF(_ items: [CollageItem], settings: CollageSettings, title: String, to file: URL) async throws {
        var pageSettings = settings
        pageSettings.layout = .storyboard
        pageSettings.width = 1584
        var mediaBox = CGRect(x: 0, y: 0, width: 792, height: 612)
        guard let consumer = CGDataConsumer(url: file as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, [kCGPDFContextTitle: title] as CFDictionary)
        else { throw CocoaError(.fileWriteUnknown) }

        for start in stride(from: 0, to: items.count, by: 6) {
            try Task.checkCancellation()
            let page = Array(items[start..<min(start + 6, items.count)])
            guard let image = render(page, settings: pageSettings) else { continue }
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: settings.background.gray, alpha: 1))
            context.fill(mediaBox)
            // Fits the rendered page inside the sheet, leaving room for a footer.
            let scale = min(mediaBox.width / Double(image.width), (mediaBox.height - 24) / Double(image.height))
            let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
            context.draw(image, in: CGRect(x: (mediaBox.width - size.width) / 2, y: mediaBox.height - size.height, width: size.width, height: size.height))
            drawText("\(title) · \(start / 6 + 1)", size: 9, bold: false, gray: settings.background.gray > 0.5 ? 0.3 : 0.7, at: CGPoint(x: 18, y: 10), maxWidth: 600, in: context)
            context.endPDFPage()
        }
        context.closePDF()
    }
}
