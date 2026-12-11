import Foundation

/// Reads a user's post and comment history from the Arctic Shift archive of Reddit.
///
/// The archive saves posts shortly after they're submitted, so it still has the ones that were
/// later deleted by the user, removed by moderators, or hidden from the profile, along with the
/// links to their media.
struct RedditArchive {
    nonisolated struct Post: Sendable {
        let id: String
        let kind: RedditPostInfo.Kind
        let created: Date
        let permalink: URL
        let title: String
        let subreddit: String
        /// The uploaded images and videos, in gallery order.
        let mediaURLs: [URL]
        /// Why the post was taken down when the archive last saw it, e.g. `deleted`, `moderator`,
        /// or `automod_filtered`; `nil` if it was up.
        let removedBy: String?
    }

    private static let baseURL = URL(string: "https://arctic-shift.photon-reddit.com/api/")!

    /// The most items the archive returns per request.
    private static let pageSize = 100

    /// Stops after reading this many posts or comments.
    private static let itemLimit = 20_000

    /// Returns the user's archived posts with media, newest first, reporting how many posts have been read.
    func mediaPosts(forUser username: String, progress: (Int) -> Void) async throws -> [Post] {
        try await search("posts/search", username: username, progress: progress) { Self.post(from: $0) }
    }

    /// Returns the user's archived comments that contain images or media links, newest first.
    func mediaComments(forUser username: String, progress: (Int) -> Void) async throws -> [Post] {
        try await search("comments/search", username: username, progress: progress) { Self.comment(from: $0) }
    }

    private func search(
        _ path: String,
        username: String,
        progress: (Int) -> Void,
        transform: ([String: Any]) -> Post?
    ) async throws -> [Post] {
        var result: [Post] = []
        var seen = Set<String>()
        var read = 0
        var before: Int?

        while read < Self.itemLimit {
            var components = URLComponents(url: Self.baseURL.appending(path: path), resolvingAgainstBaseURL: false)
            components?.queryItems = [
                URLQueryItem(name: "author", value: username),
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "sort", value: "desc")
            ] + (before.map { [URLQueryItem(name: "before", value: String($0))] } ?? [])
            guard let url = components?.url else { break }

            let page = try await fetchPage(url)
            var added = 0
            for item in page {
                guard let id = item["id"] as? String, seen.insert(id).inserted else { continue }
                added += 1
                if let post = transform(item) {
                    result.append(post)
                }
            }
            read += added
            progress(read)

            // `before` skips the given second, so step back to just after the oldest item and rely
            // on `seen` to drop repeats; if a whole page repeats, move past that second.
            guard page.count == Self.pageSize, let oldest = page.last?["created_utc"] as? Double else { break }
            before = added == 0 ? Int(oldest) : Int(oldest) + 1

            // The archive is a free, shared service and asks clients not to hurry.
            try await Task.sleep(for: .milliseconds(400))
        }

        return result
    }

    private func fetchPage(_ url: URL) async throws -> [[String: Any]] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60

        for attempt in 0..<5 {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if (200..<300).contains(status), let posts = json?["data"] as? [[String: Any]] {
                return posts
            }
            // When busy, the archive answers with HTTP 429, a 5xx from its proxy, or an error
            // like "Timeout. Maybe slow down a bit".
            guard status == 429 || status >= 500 || json?["error"] != nil else {
                throw DownloadError.badStatus(status)
            }
            try await Task.sleep(for: .seconds(2 << attempt))
        }

        throw DownloadError.archiveUnavailable
    }

    /// Builds a post from the archive's JSON if it contains uploaded media.
    private nonisolated static func post(from item: [String: Any]) -> Post? {
        // Crossposts link to someone else's upload.
        guard item["crosspost_parent"] as? String == nil,
              let id = item["id"] as? String,
              let created = item["created_utc"] as? Double else { return nil }

        let mediaURLs = mediaURLs(in: item)
        guard !mediaURLs.isEmpty else { return nil }

        return Post(
            id: id,
            kind: .post,
            created: Date(timeIntervalSince1970: created),
            permalink: permalink(item["permalink"]) ?? URL(string: "https://www.reddit.com/comments/\(id)")!,
            title: item["title"] as? String ?? "",
            subreddit: item["subreddit"] as? String ?? "",
            mediaURLs: mediaURLs,
            removedBy: item["removed_by_category"] as? String
        )
    }

    /// Builds a comment entry from images attached to the comment or media links in its text.
    private nonisolated static func comment(from item: [String: Any]) -> Post? {
        guard let id = item["id"] as? String,
              let created = item["created_utc"] as? Double,
              let permalink = permalink(item["permalink"]) else { return nil }

        var mediaURLs = metadataURLs(in: item)
        let body = item["body"] as? String ?? ""
        let linked = LinkDetector().urls(in: body).filter(MediaHost.isMedia)
        // Inline previews in the text point at the same uploads as `media_metadata`.
        let originals = RedditPageReader.originalImageURLs(from: linked.map(\.absoluteString))
        for url in originals + linked.filter({ $0.host()?.lowercased() != "preview.redd.it" }) where !mediaURLs.contains(url) {
            mediaURLs.append(url)
        }
        guard !mediaURLs.isEmpty else { return nil }

        return Post(
            id: id,
            kind: .comment,
            created: Date(timeIntervalSince1970: created),
            permalink: permalink,
            title: item["link_title"] as? String ?? "",
            subreddit: item["subreddit"] as? String ?? "",
            mediaURLs: mediaURLs,
            removedBy: nil
        )
    }

    private nonisolated static func permalink(_ value: Any?) -> URL? {
        (value as? String).flatMap { URL(string: "https://www.reddit.com\($0)") }
    }

    /// Gallery and inline images come from `media_metadata`, ordered by `gallery_data`; other
    /// posts link straight to an image, a video, or an album.
    nonisolated static func mediaURLs(in item: [String: Any]) -> [URL] {
        let fromMetadata = metadataURLs(in: item)
        if !fromMetadata.isEmpty {
            return fromMetadata
        }

        if let string = item["url"] as? String, let url = URL(string: string), url.isWebURL, MediaHost.isMedia(url) {
            return [url]
        }

        // Text posts often link a Redgifs clip, Imgur album, or image in their body.
        let body = item["selftext"] as? String ?? ""
        guard !body.isEmpty else { return [] }
        var linked: [URL] = []
        for url in LinkDetector().urls(in: body) where MediaHost.isMedia(url) && !linked.contains(url) {
            linked.append(url)
        }
        return linked
    }

    private nonisolated static func metadataURLs(in item: [String: Any]) -> [URL] {
        guard let metadata = item["media_metadata"] as? [String: [String: Any]], !metadata.isEmpty else { return [] }

        let galleryItems = (item["gallery_data"] as? [String: Any])?["items"] as? [[String: Any]]
        let order = galleryItems?.compactMap { $0["media_id"] as? String } ?? metadata.keys.sorted()

        return order.compactMap { mediaID -> URL? in
            guard let media = metadata[mediaID], let kind = media["e"] as? String else { return nil }
            switch kind {
            case "Image":
                // `m` is the MIME type, e.g. `image/jpg` or `image/png`.
                let ext = (media["m"] as? String)?.split(separator: "/").last.map(String.init) ?? "jpg"
                return URL(string: "https://i.redd.it/\(mediaID).\(ext)")
            case "AnimatedImage":
                return URL(string: "https://i.redd.it/\(mediaID).gif")
            case "RedditVideo":
                return URL(string: "https://v.redd.it/\(media["id"] as? String ?? mediaID)")
            default:
                return nil
            }
        }
    }
}
