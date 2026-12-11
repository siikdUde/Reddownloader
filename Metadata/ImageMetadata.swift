import CoreLocation
import Foundation
import ImageIO

/// What a saved image's embedded EXIF, TIFF, and GPS data says about where, when, and with what
/// it was taken. Reddit strips this from its own uploads, but many other hosts keep it.
nonisolated struct ImageMetadata: Identifiable, Hashable, Sendable {
    var id: URL { file }

    let file: URL
    var pixelWidth: Int?
    var pixelHeight: Int?
    var cameraMake: String?
    var cameraModel: String?
    var lens: String?
    /// The app that last wrote the file, e.g. "Adobe Photoshop 25.0" or "Snapseed".
    var software: String?
    /// When the shutter fired, from DateTimeOriginal, in the photo's own time zone when it's known.
    var captureDate: Date?
    var latitude: Double?
    var longitude: Double?
    var altitude: Double?

    /// The date of the post the file was saved from, filled in by the scanner.
    var postDate: Date?
    var postTitle: String?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasLocation: Bool {
        latitude != nil && longitude != nil
    }

    /// The camera as people say it: "Apple iPhone 15 Pro", without repeating the make.
    var device: String? {
        switch (cameraMake, cameraModel) {
        case let (make?, model?):
            model.localizedStandardContains(make) ? model : "\(make) \(model)"
        case let (make?, nil): make
        case let (nil, model?): model
        case (nil, nil): nil
        }
    }

    /// Whether the file carries anything that identifies its origin.
    var isRevealing: Bool {
        device != nil || software != nil || captureDate != nil || hasLocation
    }

    /// Days between taking the photo and posting it. Negative when the photo claims to be taken
    /// after it was posted, which means its clock or metadata was changed.
    var daysBeforePost: Int? {
        guard let captureDate, let postDate else { return nil }
        return Calendar.current.dateComponents([.day], from: captureDate, to: postDate).day
    }

    /// Something about the dates a reviewer should look at: old photos posted as new, or
    /// impossible capture dates.
    var dateAnomaly: DateAnomaly? {
        guard let days = daysBeforePost else { return nil }
        if days < -1 { return .afterPost }
        if days > 30 { return .oldPhoto }
        return nil
    }

    enum DateAnomaly: Hashable, Sendable {
        case oldPhoto
        case afterPost

        var title: LocalizedStringResource {
            switch self {
            case .oldPhoto: "Taken well before it was posted"
            case .afterPost: "Capture date is after the post"
            }
        }
    }

    // MARK: - Reading

    /// Reads the metadata without decoding the image.
    static func read(_ file: URL) -> ImageMetadata {
        var metadata = ImageMetadata(file: file)
        guard
            let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return metadata }

        metadata.pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int
        metadata.pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int

        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]

        metadata.cameraMake = cleaned(tiff[kCGImagePropertyTIFFMake])
        metadata.cameraModel = cleaned(tiff[kCGImagePropertyTIFFModel])
        metadata.software = cleaned(tiff[kCGImagePropertyTIFFSoftware])
        metadata.lens = cleaned(exif[kCGImagePropertyExifLensModel])

        if let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? tiff[kCGImagePropertyTIFFDateTime] as? String {
            metadata.captureDate = date(from: original, offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
        }

        if
            let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
            let longitude = gps[kCGImagePropertyGPSLongitude] as? Double,
            latitude != 0 || longitude != 0
        {
            // EXIF stores magnitudes with a separate N/S and E/W reference.
            let south = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S"
            let west = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W"
            metadata.latitude = south ? -latitude : latitude
            metadata.longitude = west ? -longitude : longitude
            metadata.altitude = gps[kCGImagePropertyGPSAltitude] as? Double
        }
        return metadata
    }

    private static func cleaned(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// EXIF dates look like "2024:05:17 14:03:22", with an optional "+02:00" offset stored apart.
    private static func date(from string: String, offset: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset, !offset.isEmpty {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            if let date = formatter.date(from: string + offset) { return date }
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: string)
    }
}
