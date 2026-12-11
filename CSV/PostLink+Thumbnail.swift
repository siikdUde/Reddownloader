import Foundation

extension PostLink {
    /// A still image that can stand in for the post in the grid, if one is known before downloading.
    var thumbnailURL: URL? {
        let candidates = [url] + (redditPost?.archivedMediaURLs ?? [])
        guard let image = candidates.first(where: Self.isStillImage) else { return nil }

        // Imgur serves a medium-sized copy when `m` is added to the file name, which keeps the grid light.
        if image.host()?.lowercased() == "i.imgur.com" {
            let name = image.deletingPathExtension().lastPathComponent
            return URL(string: "https://i.imgur.com/\(name)m.\(image.pathExtension)")
        }
        return image
    }

    private static func isStillImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ext != "gif" && ImageLinkExtractor.imageExtensions.contains(ext)
    }
}
