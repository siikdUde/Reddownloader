import Foundation

/// The metadata of every image saved for a job, with the tallies the Metadata Forensics panel shows.
nonisolated struct MetadataScan: Sendable {
    let images: [ImageMetadata]

    var revealing: [ImageMetadata] { images.filter(\.isRevealing) }
    var located: [ImageMetadata] { images.filter(\.hasLocation) }
    var anomalies: [ImageMetadata] { images.filter { $0.dateAnomaly != nil } }

    /// Cameras and phones, most used first.
    var devices: [(name: String, count: Int)] {
        Self.tally(images.compactMap(\.device))
    }

    /// Editing apps and firmware that wrote the files, most used first.
    var software: [(name: String, count: Int)] {
        Self.tally(images.compactMap(\.software))
    }

    /// Reads every image's metadata off the main actor, matching each file to its post's date.
    @concurrent
    static func scan(_ items: [ExportItem], progress: @escaping @Sendable (Int, Int) async -> Void) async -> MetadataScan {
        let files = items.flatMap { item in
            item.files
                .filter { ImageFingerprint.imageExtensions.contains($0.pathExtension.lowercased()) }
                .map { (file: $0, item: item) }
        }
        var images: [ImageMetadata] = []
        images.reserveCapacity(files.count)
        for (offset, entry) in files.enumerated() {
            if Task.isCancelled { break }
            var metadata = ImageMetadata.read(entry.file)
            metadata.postDate = entry.item.created
            metadata.postTitle = entry.item.title
            images.append(metadata)
            if offset % 25 == 0 || offset == files.count - 1 {
                await progress(offset + 1, files.count)
            }
        }
        return MetadataScan(images: images)
    }

    /// A CSV of every image with identifying metadata, for spreadsheets and case files.
    func csv() -> String {
        var lines = ["file,post_date,capture_date,device,lens,software,latitude,longitude,altitude,width,height,flag"]
        let dateFormat = Date.ISO8601FormatStyle()
        for image in revealing {
            let fields: [String] = [
                image.file.lastPathComponent,
                image.postDate.map { dateFormat.format($0) } ?? "",
                image.captureDate.map { dateFormat.format($0) } ?? "",
                image.device ?? "",
                image.lens ?? "",
                image.software ?? "",
                image.latitude.map { String($0) } ?? "",
                image.longitude.map { String($0) } ?? "",
                image.altitude.map { String($0) } ?? "",
                image.pixelWidth.map { String($0) } ?? "",
                image.pixelHeight.map { String($0) } ?? "",
                image.dateAnomaly.map { String(localized: $0.title) } ?? ""
            ]
            lines.append(fields.map(Self.escaped).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func escaped(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }

    private static func tally(_ names: [String]) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for name in names {
            counts[name, default: 0] += 1
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }
}
