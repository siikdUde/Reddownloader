import UniformTypeIdentifiers

/// The file type images are converted to.
nonisolated enum ConversionFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case heic
    case png

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .png: "PNG"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .jpeg: "Opens everywhere"
        case .heic: "About half the size of JPEG"
        case .png: "Lossless, largest files"
        }
    }

    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        case .png: .png
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        case .png: "png"
        }
    }

    /// PNG ignores quality.
    var isLossy: Bool {
        self != .png
    }
}

/// How the Media Converter rewrites images.
nonisolated struct ConversionSettings: Hashable, Sendable {
    var format = ConversionFormat.jpeg
    /// 0–1, for JPEG and HEIC.
    var quality = 0.85
    /// The longest side in pixels, or `nil` to keep the original size. Images are never enlarged.
    var maxDimension: Int?
    /// Drops EXIF, GPS, and every other embedded property, so shared copies can't leak location.
    var stripsMetadata = true
    /// Animated GIFs and WebPs would lose their animation, so they're left alone unless asked.
    var includesAnimated = false

    static let sizeChoices: [Int?] = [nil, 4096, 2560, 2048, 1600, 1080, 720]

    /// The folder the converted copies go in, inside the job's folder.
    var folderName: String {
        var name = "Converted \(String(localized: format.title))"
        if let maxDimension {
            name += " \(maxDimension)px"
        }
        return name
    }
}
