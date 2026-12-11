import Foundation
import UniformTypeIdentifiers

/// Fetches a post page, finds its images and videos, and saves them into the job's folder.
nonisolated struct ImageDownloader: Sendable {
    let jobFolder: URL
    let options: DownloadOptions
    private let session: URLSession
    private let duplicates: DuplicateFilter?

    /// Many sites serve stripped-down or empty pages to unknown clients, so present as Safari.
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    init(jobFolder: URL, options: DownloadOptions) {
        self.jobFolder = jobFolder
        self.options = options
        duplicates = options.skipDuplicates ? DuplicateFilter() : nil

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        // Enough connections that every post in flight can fetch at once.
        configuration.httpMaximumConnectionsPerHost = max(6, options.concurrentPosts)
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    @concurrent func process(_ link: PostLink) async -> LinkResult {
        let linkPrefix = FolderNaming.filePrefix(for: link)

        // Media the archive saved for a Reddit profile post, if it was scanned.
        let archivedURLs = scoped(link.redditPost?.archivedMediaURLs ?? [])

        do {
            var found = FoundMedia()

            if let post = link.redditPost, post.kind == .comment || post.visibility != .visible, !archivedURLs.isEmpty {
                // Deleted, removed, and hidden posts can't be read on Reddit, and a comment's link
                // leads to the whole thread, so use the archived links.
                found.mediaURLs = archivedURLs
            } else {
                do {
                    found = try await findMedia(for: link)
                } catch where !isCancellation(error) && !archivedURLs.isEmpty {
                    // The post may have been taken down since the profile was read; fall back to the archive.
                    found = FoundMedia()
                }
                if found.mediaURLs.isEmpty {
                    found.mediaURLs = archivedURLs
                }
            }

            // Albums expand into the files they contain.
            let mediaURLs = try await expandAlbums(found.mediaURLs)
            guard !mediaURLs.isEmpty else {
                return LinkResult(linkID: link.id, status: .noImages, bytesSaved: 0)
            }

            let fileManager = FileManager.default
            try fileManager.createDirectory(at: jobFolder, withIntermediateDirectories: true)
            let existingFiles = (try? fileManager.contentsOfDirectory(atPath: jobFolder.path(percentEncoded: false))) ?? []
            let width = max(2, String(mediaURLs.count).count)

            var saved = 0
            var existing = 0
            var skipped = 0
            var duplicateCount = 0
            var recovered = 0
            var bytes: Int64 = 0
            var files: [URL] = []

            for (offset, mediaURL) in mediaURLs.enumerated() {
                try Task.checkCancellation()

                // Files are prefixed with their row or post and their position in it, so
                // re-running the same job skips anything that was already downloaded.
                let prefix = "\(linkPrefix)_\(FolderNaming.zeroPadded(offset + 1, width: width))_"
                if existingFiles.contains(where: { $0.hasPrefix(prefix) }) {
                    existing += 1
                    continue
                }

                do {
                    switch try await save(mediaURL, prefix: prefix, found: found, link: link) {
                    case .saved(let size, let fromArchive, let file):
                        saved += 1
                        bytes += size
                        files.append(file)
                        if fromArchive {
                            recovered += 1
                        }
                    case .tooSmall:
                        skipped += 1
                    case .duplicate:
                        duplicateCount += 1
                    }
                } catch let error where isCancellation(error) {
                    throw CancellationError()
                } catch {
                    skipped += 1
                }
            }

            if saved + existing + duplicateCount == 0 {
                if link.redditPost != nil, skipped == mediaURLs.count {
                    let message = String(localized: "Reddit deleted the media and no archived copy was found.")
                    return LinkResult(linkID: link.id, status: .failed(message), bytesSaved: 0)
                }
                return LinkResult(linkID: link.id, status: .noImages, bytesSaved: 0)
            }

            return LinkResult(
                linkID: link.id,
                status: .finished(saved: saved, existing: existing, skipped: skipped, duplicates: duplicateCount, recovered: recovered),
                bytesSaved: bytes,
                savedFiles: files
            )
        } catch let error where isCancellation(error) {
            return LinkResult(linkID: link.id, status: .cancelled, bytesSaved: 0)
        } catch {
            return LinkResult(linkID: link.id, status: .failed(error.localizedDescription), bytesSaved: 0)
        }
    }

    // MARK: - Finding media

    /// The media found for a link, plus the link's own response when it was a media file itself.
    private struct FoundMedia {
        var mediaURLs: [URL] = []
        var pageData = Data()
        var pageResponse = URLResponse()
        var directMedia = false
    }

    private func findMedia(for link: PostLink) async throws -> FoundMedia {
        var found = FoundMedia()

        if let postID = RedditPageReader.postID(from: link.url) {
            // Reddit pages only show a logo until JavaScript runs, so render them in WebKit.
            let galleryURLs = try await RedditPageReader.shared.mediaURLs(forPost: postID)
            found.mediaURLs = scoped(galleryURLs)
            return found
        }

        // Videos, albums, and viewer pages are resolved per host when saving.
        if MediaHost.isVideo(link.url) || MediaHost.imgurAlbumID(from: link.url) != nil || MediaHost.directURL(for: link.url) != link.url {
            found.mediaURLs = [link.url]
            return found
        }

        (found.pageData, found.pageResponse) = try await fetch(link.url, referer: nil)

        // The post link may point straight at an image rather than a page.
        found.directMedia = isMedia(found.pageResponse, url: link.url)
        if found.directMedia {
            found.mediaURLs = [link.url]
        } else {
            found.mediaURLs = pageImages(found.pageData, response: found.pageResponse, url: link.url)
        }
        return found
    }

    private func pageImages(_ data: Data, response: URLResponse, url: URL) -> [URL] {
        ImageLinkExtractor.imageURLs(
            inHTML: String(decoding: data, as: UTF8.self),
            pageURL: response.url ?? url,
            scope: options.scope,
            scanScripts: options.scanScripts
        )
    }

    /// Replaces Imgur album links with their files, through the API when a Client ID is set and
    /// from the album's web page otherwise. Also drops videos when they're turned off.
    private func expandAlbums(_ urls: [URL]) async throws -> [URL] {
        var result: [URL] = []

        for url in urls {
            guard let albumID = MediaHost.imgurAlbumID(from: url) else {
                result.append(url)
                continue
            }

            var files: [URL] = []
            if !options.imgurClientID.isEmpty {
                files = (try? await MediaResolver.shared.imgurAlbumURLs(id: albumID, clientID: options.imgurClientID)) ?? []
            }
            if files.isEmpty, let (data, response) = try? await fetch(url, referer: nil) {
                files = pageImages(data, response: response, url: url)
            }
            result += scoped(files)
        }

        return options.includeVideos ? result : result.filter { !MediaHost.isVideo($0) }
    }

    private func scoped(_ urls: [URL]) -> [URL] {
        options.scope == .previewOnly ? Array(urls.prefix(1)) : urls
    }

    // MARK: - Saving

    private enum SaveOutcome {
        case saved(bytes: Int64, fromArchive: Bool, file: URL)
        case tooSmall
        case duplicate
    }

    private func save(_ url: URL, prefix: String, found: FoundMedia, link: PostLink) async throws -> SaveOutcome {
        if let videoID = MediaHost.redditVideoID(from: url) {
            return try await saveRedditVideo(id: videoID, prefix: prefix, link: link)
        }

        let source = if let clipID = MediaHost.redgifsID(from: url) {
            try await MediaResolver.shared.redgifsVideoURL(id: clipID)
        } else {
            MediaHost.directURL(for: url)
        }

        let (data, response, fromArchive) = if found.directMedia {
            (found.pageData, found.pageResponse, false)
        } else {
            try await fetchMedia(source, referer: Self.referer(for: source, postURL: link.url), triesArchive: link.redditPost != nil)
        }

        // The size limit is meant for icons and tracking pixels, not short clips.
        let isVideo = response.mimeType?.lowercased().hasPrefix("video/") ?? false
        if !isVideo, data.count < options.minimumImageBytes {
            return .tooSmall
        }
        if let duplicates, await !duplicates.isNew(data) {
            return .duplicate
        }

        let baseName = FolderNaming.sanitize(url.deletingPathExtension().lastPathComponent, maxLength: 40)
        let file = jobFolder.appending(path: "\(prefix)\(baseName).\(fileExtension(for: response, url: source))")
        try data.write(to: file, options: .atomic)
        applyPostDate(to: file, from: link)
        return .saved(bytes: Int64(data.count), fromArchive: fromArchive, file: file)
    }

    private func saveRedditVideo(id: String, prefix: String, link: PostLink) async throws -> SaveOutcome {
        let file = jobFolder.appending(path: "\(prefix)\(id).mp4")
        try await RedditVideo.download(id: id, to: file) { url in
            try await fetch(url, referer: nil).0
        }

        if let duplicates, await !duplicates.isNew(fileAt: file) {
            try? FileManager.default.removeItem(at: file)
            return .duplicate
        }
        applyPostDate(to: file, from: link)
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return .saved(bytes: Int64(size), fromArchive: false, file: file)
    }

    /// Dates files by when they were posted, so Finder and Photos sort them in posting order.
    private func applyPostDate(to file: URL, from link: PostLink) {
        guard options.usesPostDates, let date = link.redditPost?.created else { return }
        try? FileManager.default.setAttributes(
            [.creationDate: date, .modificationDate: date],
            ofItemAtPath: file.path(percentEncoded: false)
        )
    }

    // MARK: - Networking

    /// Fetches a media file. When `triesArchive` is set and the original is gone, the Wayback
    /// Machine's earliest copy is tried instead, and the result says so.
    /// The page a media request claims to come from. Most hosts want the post, but Redgifs'
    /// CDN refuses any request that comes from Reddit with HTTP 403.
    nonisolated static func referer(for source: URL, postURL: URL) -> URL {
        if let host = source.host()?.lowercased(), host == "redgifs.com" || host.hasSuffix(".redgifs.com"),
           let redgifs = URL(string: "https://www.redgifs.com/") {
            return redgifs
        }
        return postURL
    }

    private func fetchMedia(_ url: URL, referer: URL, triesArchive: Bool) async throws -> (Data, URLResponse, Bool) {
        do {
            let (data, response) = try await fetch(url, referer: referer)
            // Imgur answers deleted images with a small "removed" placeholder rather than an error.
            guard isMedia(response, url: url), response.url?.lastPathComponent != "removed.png" else {
                throw DownloadError.notAnImage
            }
            return (data, response, false)
        } catch let error where triesArchive && !isCancellation(error) {
            // `2id_` redirects to the capture nearest the year 2 (the earliest) and serves the raw file.
            guard let archived = URL(string: "https://web.archive.org/web/2id_/" + url.absoluteString) else { throw error }
            let (data, response) = try await fetch(archived, referer: nil)
            guard isMedia(response, url: url) else { throw error }
            return (data, response, true)
        }
    }

    private func fetch(_ url: URL, referer: URL?) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        // Hosts like i.redd.it redirect requests that prefer HTML to a viewer page full of
        // logos and avatars, so ask for the file itself when the URL looks like one.
        let accept = ImageLinkExtractor.hasImageExtension(url.absoluteString) || MediaHost.isVideo(url)
            ? "image/avif,image/webp,image/*,video/*,*/*;q=0.8"
            : "text/html,image/avif,image/webp,image/*,*/*;q=0.8"
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let referer {
            // Some image hosts block hotlinking unless the request comes from the post page.
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw DownloadError.badStatus(http.statusCode)
        }
        return (data, response)
    }

    private func isMedia(_ response: URLResponse, url: URL) -> Bool {
        let mimeType = response.mimeType?.lowercased() ?? ""
        if mimeType == "image/svg+xml" {
            return false
        }
        if mimeType.hasPrefix("image/") || (options.includeVideos && mimeType.hasPrefix("video/")) {
            return true
        }
        // Some CDNs label files as generic binary data, so fall back to the file extension.
        let isGeneric = mimeType.isEmpty || mimeType == "application/octet-stream" || mimeType == "binary/octet-stream"
        let ext = url.pathExtension.lowercased()
        return isGeneric && (ImageLinkExtractor.imageExtensions.contains(ext) || (options.includeVideos && ["mp4", "webm", "mov"].contains(ext)))
    }

    private func fileExtension(for response: URLResponse, url: URL) -> String {
        if let mimeType = response.mimeType,
           let type = UTType(mimeType: mimeType),
           type.conforms(to: .image) || type.conforms(to: .audiovisualContent),
           let ext = type.preferredFilenameExtension {
            return ext
        }
        let pathExtension = url.pathExtension.lowercased()
        return pathExtension.isEmpty ? "jpg" : pathExtension
    }

    private func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError {
            return true
        }
        return (error as? URLError)?.code == .cancelled
    }
}
