import Foundation
import WebKit

/// Lists the posts a Reddit user has submitted, as shown on their profile.
///
/// Like ``RedditPageReader``, this renders Reddit in an offscreen web view, because plain
/// requests only get a logo page. The profile's "submitted" feed loads more posts as it
/// scrolls, so the reader keeps scrolling until no new posts appear.
final class RedditProfileReader {
    /// Stops collecting after this many posts.
    private static let postLimit = 2_000

    /// How many scrolls in a row may add nothing before the feed counts as finished.
    private static let idleScrollLimit = 4

    /// How long to wait for the profile before reloading it once, and before giving up.
    private static let reloadAfter = Duration.seconds(15)
    private static let loadTimeout = Duration.seconds(40)

    nonisolated struct Post: Sendable {
        /// The base-36 post ID, e.g. `1ydrden`.
        let id: String
        /// What the post links to: an image, a gallery, or the post itself for text posts.
        let url: URL
        let permalink: URL
        let created: Date?
        let title: String
        /// Without the `r/` prefix.
        let subreddit: String
        let isRemoved: Bool

        /// Whether the post's content is an image, gallery, video, or album, rather than text or an outside link.
        var isMediaPost: Bool {
            MediaHost.isMedia(url)
        }
    }

    /// Accepts `name`, `u/name`, `/u/name`, or a profile URL, and returns the bare username.
    nonisolated static func username(from input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: text), url.host() != nil {
            let parts = url.pathComponents.filter { $0 != "/" }
            if let index = parts.firstIndex(where: { $0 == "user" || $0 == "u" }), index + 1 < parts.count {
                text = parts[index + 1]
            }
        }
        for prefix in ["/u/", "u/", "/user/", "user/", "@"] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }

        // Reddit usernames are 3–20 letters, digits, underscores, or hyphens.
        let isValid = (3...20).contains(text.count) && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        return isValid ? text : nil
    }

    /// Returns every post on the user's profile, newest first, reporting the count as it grows.
    func posts(forUser username: String, progress: @escaping (Int) -> Void) async throws -> [Post] {
        guard let url = URL(string: "https://www.reddit.com/user/\(username)/submitted/") else {
            throw DownloadError.redditProfileNotFound(username)
        }

        let webView = OffscreenWebView.make(height: 2400)
        webView.load(URLRequest(url: url))
        defer { webView.stopLoading() }

        var posts: [String: Post] = [:]
        var order: [String] = []
        var idleScrolls = 0
        var sawFeed = false
        var hasReloaded = false
        let clock = ContinuousClock()
        let started = clock.now

        while posts.count < Self.postLimit {
            try await Task.sleep(for: .milliseconds(sawFeed ? 1500 : 500))

            let result = await OffscreenWebView.evaluate(Self.collectScript, in: webView) as? [String: Any]
            switch result?["state"] as? String {
            case "missing":
                throw DownloadError.redditProfileNotFound(username)
            case "suspended":
                throw DownloadError.redditProfileSuspended(username)
            case "blocked":
                throw DownloadError.redditRateLimited
            case "ready":
                sawFeed = true
            default:
                if sawFeed {
                    // The feed was showing but stopped answering; keep what's been found.
                    idleScrolls += 1
                    if idleScrolls >= Self.idleScrollLimit {
                        return order.compactMap { posts[$0] }
                    }
                    continue
                }
                // Still on Reddit's logo page. Reload once in case the first load stalled.
                let waited = clock.now - started
                if !hasReloaded, waited > Self.reloadAfter {
                    hasReloaded = true
                    webView.reload()
                } else if waited > Self.loadTimeout {
                    throw DownloadError.redditPageTimedOut
                }
                continue
            }

            let before = posts.count
            for item in result?["posts"] as? [[String: Any]] ?? [] {
                guard let rawID = item["id"] as? String,
                      let permalinkString = item["permalink"] as? String,
                      let permalink = URL(string: permalinkString, relativeTo: url)?.absoluteURL else { continue }
                let id = rawID.hasPrefix("t3_") ? String(rawID.dropFirst(3)) : rawID
                guard posts[id] == nil else { continue }

                let contentURL = (item["url"] as? String).flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
                posts[id] = Post(
                    id: id,
                    url: contentURL ?? permalink,
                    permalink: permalink,
                    created: (item["created"] as? String).flatMap(Self.date),
                    title: item["title"] as? String ?? "",
                    subreddit: item["subreddit"] as? String ?? "",
                    isRemoved: item["removed"] as? Bool ?? false
                )
                order.append(id)
            }
            progress(posts.count)

            idleScrolls = posts.count == before ? idleScrolls + 1 : 0
            let reachedEnd = result?["end"] as? Bool ?? false
            if idleScrolls >= Self.idleScrollLimit || (reachedEnd && idleScrolls >= 1) {
                break
            }
            _ = await OffscreenWebView.evaluate("window.scrollTo(0, document.documentElement.scrollHeight)", in: webView)
        }

        return order.compactMap { posts[$0] }
    }

    /// Reads timestamps like `2026-12-05T20:26:54.276000+0000`, which Reddit always gives in UTC.
    private nonisolated static func date(from text: String) -> Date? {
        try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601)
    }

    /// Reports the page state and every post rendered so far. Each post's `content-href` is the
    /// image or gallery it links to; removed posts are flagged so they show up as such. The feed
    /// is finished once its "more posts" loader is gone.
    private static let collectScript = """
    (() => {
        const text = document.body ? document.body.innerText : '';
        if (/nobody on Reddit goes by that name|page not found/i.test(text) && !document.querySelector('shreddit-post')) {
            return { state: 'missing' };
        }
        if (/this account has been suspended/i.test(text) && !document.querySelector('shreddit-post')) {
            return { state: 'suspended' };
        }
        if (/whoa there|too many requests|you've been blocked|blocked by network security/i.test(text) && !document.querySelector('shreddit-post')) {
            return { state: 'blocked' };
        }
        const feed = document.querySelector('shreddit-feed, shreddit-profile-feed, [data-testid="profile-feed"]');
        const posts = [...document.querySelectorAll('shreddit-post')];
        if (!feed && posts.length === 0) {
            return /hasn.t posted|no posts yet|u\\/\\S+ hasn/i.test(text) ? { state: 'ready', posts: [], end: true } : { state: 'loading' };
        }
        return {
            state: 'ready',
            end: !document.querySelector('faceplate-partial[src*="more-posts"]'),
            posts: posts.map((post) => ({
                id: post.getAttribute('id') || post.getAttribute('permalink'),
                url: post.getAttribute('content-href'),
                permalink: post.getAttribute('permalink'),
                created: post.getAttribute('created-timestamp'),
                title: post.getAttribute('post-title'),
                subreddit: post.getAttribute('subreddit-name'),
                removed: /removed|deleted/i.test(post.getAttribute('item-state') || '') || /this post was (removed|deleted)/i.test(post.innerText)
            }))
        };
    })()
    """
}
