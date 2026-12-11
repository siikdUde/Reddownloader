import Foundation
import WebKit

/// Reads live facts from Reddit's own pages: an account's profile card and the current wording
/// of a comment. Reddit blocks its JSON endpoints and script requests for visitors who aren't
/// logged in, but serves ordinary pages, so this loads each page in a hidden web view, the same way
/// the profile reader does, and reads what Reddit rendered.
final class RedditLiveClient {
    enum Failure: LocalizedError {
        case noAnswer

        var errorDescription: String? {
            switch self {
            case .noAnswer: String(localized: "Reddit’s page didn’t finish loading. Try again in a minute.")
            }
        }
    }

    /// What an account's profile page shows to someone who isn't logged in.
    struct Profile {
        enum State {
            case active
            case suspended
            /// "Nobody on Reddit goes by that name": never existed, deleted, or hidden by Reddit.
            case missing
        }

        var state = State.missing
        var totalKarma: Int?
        var postKarma: Int?
        var commentKarma: Int?
        var contributions: Int?
        var created: Date?
        var bio = ""
        var moderates: [String] = []
        var trophies: [String] = []
        var iconURL: URL?
    }

    /// The current state of one comment on its page.
    struct LiveComment {
        let author: String
        let body: String
    }

    private var webView: WKWebView?

    func profile(of username: String) async throws -> Profile {
        guard let url = URL(string: "https://www.reddit.com/user/\(username)/") else { throw Failure.noAnswer }
        guard let result = try await load(url, reading: Self.profileScript) as? [String: Any] else { throw Failure.noAnswer }

        var profile = Profile()
        switch result["state"] as? String {
        case "suspended": profile.state = .suspended
        case "ok": profile.state = .active
        default: return profile
        }
        profile.totalKarma = result["total"] as? Int
        profile.postKarma = result["post"] as? Int
        profile.commentKarma = result["comment"] as? Int
        profile.contributions = result["contributions"] as? Int
        profile.created = (result["cake"] as? String).flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) }
        profile.bio = result["bio"] as? String ?? ""
        profile.moderates = result["mods"] as? [String] ?? []
        profile.trophies = result["trophies"] as? [String] ?? []
        profile.iconURL = (result["icon"] as? String).flatMap(URL.init(string:))
        return profile
    }

    /// The comment as its page shows it now, or `nil` if the page has no such comment.
    func comment(id: String, postID: String, subreddit: String) async throws -> LiveComment? {
        guard let url = URL(string: "https://www.reddit.com/r/\(subreddit)/comments/\(postID)/comment/\(id)/") else { return nil }
        let script = """
        (() => {
          const text = document.body ? document.body.innerText : '';
          const c = document.querySelector('shreddit-comment[thingid="t1_\(id)"]');
          if (!c) return document.readyState === 'complete' && /page not found|nobody on Reddit/i.test(text) ? { missing: true } : null;
          const body = c.querySelector(':scope > [slot="comment"]') || c.querySelector('[slot="comment"]');
          return { author: c.getAttribute('author') || '', body: body ? body.innerText.trim() : '' };
        })()
        """
        guard let result = try await load(url, reading: script) as? [String: Any], result["missing"] == nil else { return nil }
        return LiveComment(author: result["author"] as? String ?? "", body: result["body"] as? String ?? "")
    }

    func close() {
        webView?.stopLoading()
        webView = nil
    }

    /// Opens `url` and runs `script` until it returns something, which it does once the parts it
    /// reads have rendered.
    private func load(_ url: URL, reading script: String) async throws -> Any? {
        let webView = webView ?? OffscreenWebView.make(height: 2400)
        self.webView = webView
        // Until the new page replaces it, the old one is still there to read; marking it means
        // its answer is never mistaken for the new page's.
        _ = await OffscreenWebView.evaluate("window.__reddownloaderStale = true", in: webView)
        webView.load(URLRequest(url: url))
        let guarded = "window.__reddownloaderStale ? null : \(script)"
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(25)
        while clock.now < deadline {
            try await Task.sleep(for: .milliseconds(700))
            if let result = await OffscreenWebView.evaluate(guarded, in: webView), !(result is NSNull) {
                return result
            }
        }
        webView.stopLoading()
        throw Failure.noAnswer
    }

    /// Reads the profile card. Returns `null` until the karma figure has rendered, so the caller
    /// keeps waiting; a missing or suspended account answers straight away.
    private static let profileScript = """
    (() => {
      const text = document.body ? document.body.innerText : '';
      if (/nobody on Reddit goes by that name/i.test(text)) return { state: 'missing' };
      if (/account has been (permanently )?suspended/i.test(text)) return { state: 'suspended' };
      const karma = document.querySelector('[data-testid="karma-number"]');
      if (!karma) return null;
      const number = (s) => { const n = parseInt((s || '').replace(/[^0-9]/g, ''), 10); return isNaN(n) ? null : n; };
      const tip = karma.closest('faceplate-tooltip');
      // The breakdown sits in a hidden tooltip, which has text content but no rendered text.
      const split = tip ? tip.textContent : '';
      const post = split.match(/([0-9,]+)\\s*post karma/i);
      const comment = split.match(/([0-9,]+)\\s*comment karma/i);
      const cake = document.querySelector('time[data-testid="cake-day"]');
      const contributions = document.querySelector('[data-testid="contribution-count"]');
      const icon = document.querySelector('[data-testid="profile-icon"] img');

      const sidebar = (karma.closest('aside, [slot="sidebar"], #right-sidebar-container') || document.body);
      const lines = sidebar.innerText.split('\\n').map(s => s.trim()).filter(s => s);
      const section = (heading, stops) => {
        const start = lines.findIndex(l => l.toUpperCase() === heading);
        if (start < 0) return [];
        const out = [];
        for (const line of lines.slice(start + 1)) {
          if (stops.includes(line.toUpperCase())) break;
          out.push(line);
        }
        return out;
      };
      const mods = section('MODERATOR OF THESE COMMUNITIES', ['VIEW ALL', 'TROPHY CASE']).filter(l => l.startsWith('r/'));

      // The bio sits between the Follow button and the karma figure.
      const follow = lines.indexOf('Follow');
      const karmaLabel = lines.indexOf('Karma');
      const bio = follow >= 0 && karmaLabel > follow + 2 ? lines.slice(follow + 1, karmaLabel - 1).join('\\n') : '';

      let trophies = [];
      const heading = [...sidebar.querySelectorAll('h2, h3, span, div, p')].find(e => e.childElementCount === 0 && e.textContent.trim().toUpperCase() === 'TROPHY CASE');
      for (let box = heading; box && box !== sidebar; box = box.parentElement) {
        const items = box.querySelectorAll('li');
        if (items.length) {
          // The same box can hold the moderated communities, which aren't trophies.
          trophies = [...items].map(li => li.innerText.split('\\n')[0].trim()).filter(t => t && !t.startsWith('r/') && !/^Join$/i.test(t));
          break;
        }
      }

      return {
        state: 'ok', total: number(karma.innerText),
        post: post ? number(post[1]) : null, comment: comment ? number(comment[1]) : null,
        contributions: contributions ? number(contributions.innerText) : null,
        cake: cake ? cake.getAttribute('datetime') : null,
        bio, mods, trophies: [...new Set(trophies)], icon: icon ? icon.src : null
      };
    })()
    """
}
