import Foundation
import WebKit

/// Reads the images and videos of a Reddit post by rendering it in an offscreen web view.
///
/// Reddit answers plain page requests with a page that only shows its logo until
/// JavaScript runs, so `reddit.com/gallery/…` links have nothing to extract from
/// their HTML. A real WebKit view runs that JavaScript like Safari would, and the
/// post's images are then read from the rendered page.
final class RedditPageReader {
    static let shared = RedditPageReader()

    /// How long to wait for a post to appear before giving up.
    private static let timeout = Duration.seconds(30)

    /// How many posts may render at once. Kept low so Reddit isn't flooded with page loads.
    var pagesAtOnce = 2

    private var rendering = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    private init() {}

    /// Returns the post ID for Reddit post, gallery, and short links, or `nil` for other URLs.
    nonisolated static func postID(from url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }

        if host == "redd.it" {
            return parts.first
        }
        guard host == "reddit.com" || host.hasSuffix(".reddit.com") else { return nil }

        if let index = parts.firstIndex(where: { $0 == "gallery" || $0 == "comments" }), index + 1 < parts.count {
            return parts[index + 1]
        }
        return nil
    }

    func mediaURLs(forPost postID: String) async throws -> [URL] {
        guard let url = URL(string: "https://www.reddit.com/comments/\(postID)") else { return [] }

        await waitForTurn()
        defer { finishTurn() }
        try Task.checkCancellation()
        return try await render(url)
    }

    /// Waits until fewer than `pagesAtOnce` posts are rendering.
    private func waitForTurn() async {
        if rendering < max(pagesAtOnce, 1) {
            rendering += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot straight to the next waiting post, or frees it.
    private func finishTurn() {
        if waiting.isEmpty {
            rendering -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }

    private func render(_ url: URL) async throws -> [URL] {
        let webView = OffscreenWebView.make(height: 1600)
        webView.load(URLRequest(url: url))
        defer { webView.stopLoading() }

        let clock = ContinuousClock()
        let deadline = clock.now + Self.timeout
        var previous: [URL]?
        var readyPolls = 0

        while clock.now < deadline {
            try await Task.sleep(for: .milliseconds(500))

            // `nil` until the post element exists, i.e. while the logo page is still showing.
            let result = await OffscreenWebView.evaluate(Self.collectScript, in: webView)
            if result as? String == "removed" {
                throw DownloadError.redditPostRemoved
            }
            guard let strings = result as? [String] else {
                continue
            }

            // The post's own video or album link comes first, then the original images.
            let linked = strings.compactMap { URL(string: $0) }.filter { MediaHost.isVideo($0) || MediaHost.imgurAlbumID(from: $0) != nil }
            let urls = Array(linked.prefix(1)) + Self.originalImageURLs(from: strings)
            readyPolls += 1

            // Wait until two polls agree so lazily inserted gallery slides are included.
            if urls == previous, !urls.isEmpty || readyPolls >= 6 {
                return urls
            }
            previous = urls
        }

        if let previous {
            return previous
        }
        throw DownloadError.redditPageTimedOut
    }

    /// Maps Reddit's resized previews to the untouched originals on i.redd.it, in page order.
    nonisolated static func originalImageURLs(from strings: [String]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []

        for string in strings {
            guard let url = URL(string: string), url.isWebURL, let host = url.host()?.lowercased() else { continue }
            guard host == "i.redd.it" || host == "preview.redd.it" else { continue }

            // Preview names look like `some-title-v0-abc123.jpeg`; the original is `abc123.jpeg`.
            var name = url.deletingPathExtension().lastPathComponent
            if let range = name.range(of: "-v0-", options: .backwards) {
                name = String(name[range.upperBound...])
            }
            let ext = url.pathExtension.lowercased()
            guard !name.isEmpty, ImageLinkExtractor.imageExtensions.contains(ext),
                  let original = URL(string: "https://i.redd.it/\(name).\(ext)") else { continue }

            if seen.insert(name).inserted {
                result.append(original)
            }
        }

        return result
    }

    /// Collects image URLs from the post itself (not comments or avatars), `null` before it renders,
    /// or `"removed"` when Reddit has taken the post down.
    private static let collectScript = """
    (() => {
        const post = document.querySelector('shreddit-post');
        if (!post) { return null; }
        if (/this post was (removed|deleted)/i.test(post.innerText)) { return 'removed'; }
        const urls = [];
        const add = (value) => { if (value) { urls.push(value); } };
        add(post.getAttribute('content-href'));
        const images = [...post.querySelectorAll('img'), ...document.querySelectorAll('gallery-carousel img')];
        for (const img of images) {
            add(img.getAttribute('data-lazy-src'));
            add(img.getAttribute('src'));
            const srcset = img.getAttribute('data-lazy-srcset') || img.getAttribute('srcset');
            if (srcset) { srcset.split(', ').forEach((part) => add(part.trim().split(' ')[0])); }
        }
        if (urls.length <= 1) {
            add(document.querySelector('meta[property="og:image"]')?.getAttribute('content'));
        }
        return urls;
    })()
    """
}
