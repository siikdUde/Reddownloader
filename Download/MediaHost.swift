import Foundation

/// Recognizes links to media hosts that need more than a plain download.
nonisolated enum MediaHost {
    /// The video ID of a Reddit-hosted video, e.g. `pprc8dh15hmg1` for `https://v.redd.it/pprc8dh15hmg1`.
    static func redditVideoID(from url: URL) -> String? {
        guard url.host()?.lowercased() == "v.redd.it" else { return nil }
        return url.pathComponents.first { $0 != "/" }
    }

    /// The clip ID of a Redgifs link such as `redgifs.com/watch/<id>`, `redgifs.com/ifr/<id>`,
    /// or `i.redgifs.com/i/<id>.jpg`.
    static func redgifsID(from url: URL) -> String? {
        guard let host = url.host()?.lowercased(), host == "redgifs.com" || host.hasSuffix(".redgifs.com") else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard let index = parts.firstIndex(where: { ["watch", "ifr", "i"].contains($0) }), index + 1 < parts.count else { return nil }
        let id = (parts[index + 1] as NSString).deletingPathExtension.lowercased()
        // Thumbnail names add a suffix like `-mobile` or `-poster`.
        return id.split(separator: "-").first.map(String.init)
    }

    /// The album ID of an Imgur album or gallery link; newer links end in `<title>-<id>`.
    static func imgurAlbumID(from url: URL) -> String? {
        guard let host = url.host()?.lowercased(), host == "imgur.com" || host == "www.imgur.com" || host == "m.imgur.com" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2, parts[0] == "a" || parts[0] == "gallery" else { return nil }
        return parts[1].split(separator: "-").last.map(String.init)
    }

    /// Rewrites links that point at a viewer page or a silent preview to the file itself.
    static func directURL(for url: URL) -> URL {
        guard let host = url.host()?.lowercased() else { return url }

        if host == "i.imgur.com" || host == "imgur.com" || host == "www.imgur.com" {
            let parts = url.pathComponents.filter { $0 != "/" }
            // `.gifv` is an HTML player around an MP4 of the same name.
            if host == "i.imgur.com", url.pathExtension.lowercased() == "gifv" {
                return url.deletingPathExtension().appendingPathExtension("mp4")
            }
            // `imgur.com/<id>` is a viewer page for a single image.
            if host != "i.imgur.com", parts.count == 1, url.pathExtension.isEmpty,
               let direct = URL(string: "https://i.imgur.com/\(parts[0]).jpeg") {
                return direct
            }
        }
        return url
    }

    /// Whether the link is to a video or animation rather than a still image.
    static func isVideo(_ url: URL) -> Bool {
        if redditVideoID(from: url) != nil || redgifsID(from: url) != nil {
            return true
        }
        return ["mp4", "gifv", "webm", "mov", "m4v"].contains(url.pathExtension.lowercased())
    }

    /// Whether the link is to media this app can download: images, galleries, or videos.
    static func isMedia(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        if host == "i.redd.it" || host == "preview.redd.it" || host == "i.imgur.com" {
            return true
        }
        if (host == "reddit.com" || host.hasSuffix(".reddit.com")) && url.path().contains("/gallery/") {
            return true
        }
        return isVideo(url) || imgurAlbumID(from: url) != nil || directURL(for: url) != url
            || ImageLinkExtractor.imageExtensions.contains(url.pathExtension.lowercased())
    }
}
