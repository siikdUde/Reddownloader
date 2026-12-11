import Foundation

/// A site where a username can be checked, and how to tell from its answer whether the
/// account exists. Each rule was checked against a known account and a made-up name.
nonisolated struct SweepPlatform: Identifiable, Hashable, Sendable {
    enum Category: String, CaseIterable, Sendable {
        case code, social, creative, gaming, other

        var title: LocalizedStringResource {
            switch self {
            case .code: "Code & Tech"
            case .social: "Social"
            case .creative: "Creative"
            case .gaming: "Gaming"
            case .other: "Other"
            }
        }
    }

    enum Rule: Hashable, Sendable {
        /// 200 means found; 404, 400, or 410 mean not found.
        case status
        /// Found when a 200 answer contains the text.
        case contains(String)
        /// Found when a 200 answer doesn't contain the text.
        case lacks(String)
        /// The site blocks automatic checks, so it's offered as a link to check by hand.
        case manual
    }

    let name: String
    let category: Category
    /// The public profile, with `{u}` for the username.
    let profile: String
    /// What to request, if not the profile itself.
    var probe: String?
    var rule = Rule.status
    /// The usernames the site allows; others are skipped rather than reported as missing.
    var allowed: String?
    /// The JSON key holding the account's creation date, for sites that share it.
    var createdKey: String?

    var id: String { name }

    func url(_ template: String, _ username: String) -> URL? {
        URL(string: template.replacing("{u}", with: username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username))
    }

    static let all: [SweepPlatform] = [
        SweepPlatform(name: "GitHub", category: .code, profile: "https://github.com/{u}", probe: "https://api.github.com/users/{u}", allowed: "^[A-Za-z0-9-]{1,39}$", createdKey: "created_at"),
        SweepPlatform(name: "GitLab", category: .code, profile: "https://gitlab.com/{u}", probe: "https://gitlab.com/api/v4/users?username={u}", rule: .contains("\"username\"")),
        SweepPlatform(name: "Codeberg", category: .code, profile: "https://codeberg.org/{u}", probe: "https://codeberg.org/api/v1/users/{u}", createdKey: "created"),
        SweepPlatform(name: "Hugging Face", category: .code, profile: "https://huggingface.co/{u}", probe: "https://huggingface.co/api/users/{u}/overview", createdKey: "createdAt"),
        SweepPlatform(name: "Docker Hub", category: .code, profile: "https://hub.docker.com/u/{u}", probe: "https://hub.docker.com/v2/users/{u}/", createdKey: "date_joined"),
        SweepPlatform(name: "Replit", category: .code, profile: "https://replit.com/@{u}"),
        SweepPlatform(name: "DEV", category: .code, profile: "https://dev.to/{u}", probe: "https://dev.to/api/users/by_username?url={u}"),
        SweepPlatform(name: "Kaggle", category: .code, profile: "https://www.kaggle.com/{u}"),
        SweepPlatform(name: "Keybase", category: .code, profile: "https://keybase.io/{u}", probe: "https://keybase.io/_/api/1.0/user/lookup.json?usernames={u}", rule: .lacks("\"them\":[null]")),
        SweepPlatform(name: "Hacker News", category: .code, profile: "https://news.ycombinator.com/user?id={u}", probe: "https://hacker-news.firebaseio.com/v0/user/{u}.json", rule: .contains("\"id\""), createdKey: "created"),
        SweepPlatform(name: "Pastebin", category: .code, profile: "https://pastebin.com/u/{u}"),

        SweepPlatform(name: "X", category: .social, profile: "https://x.com/{u}", allowed: "^[A-Za-z0-9_]{1,15}$"),
        SweepPlatform(name: "Mastodon (mastodon.social)", category: .social, profile: "https://mastodon.social/@{u}", probe: "https://mastodon.social/api/v1/accounts/lookup?acct={u}", allowed: "^[A-Za-z0-9_]+$", createdKey: "created_at"),
        SweepPlatform(name: "Bluesky", category: .social, profile: "https://bsky.app/profile/{u}.bsky.social", probe: "https://public.api.bsky.app/xrpc/com.atproto.identity.resolveHandle?handle={u}.bsky.social", allowed: "^[A-Za-z0-9-]{3,18}$"),
        SweepPlatform(name: "Telegram", category: .social, profile: "https://t.me/{u}", rule: .contains("tgme_page_title"), allowed: "^[A-Za-z][A-Za-z0-9_]{4,31}$"),
        SweepPlatform(name: "Linktree", category: .social, profile: "https://linktr.ee/{u}"),
        SweepPlatform(name: "Gravatar", category: .social, profile: "https://gravatar.com/{u}", probe: "https://en.gravatar.com/{u}.json"),
        SweepPlatform(name: "Instagram", category: .social, profile: "https://www.instagram.com/{u}/", rule: .manual),
        SweepPlatform(name: "TikTok", category: .social, profile: "https://www.tiktok.com/@{u}", rule: .manual),
        SweepPlatform(name: "Threads", category: .social, profile: "https://www.threads.com/@{u}", rule: .manual),
        SweepPlatform(name: "Facebook", category: .social, profile: "https://www.facebook.com/{u}", rule: .manual),
        SweepPlatform(name: "Pinterest", category: .social, profile: "https://www.pinterest.com/{u}/", rule: .manual),

        SweepPlatform(name: "YouTube", category: .creative, profile: "https://www.youtube.com/@{u}"),
        SweepPlatform(name: "SoundCloud", category: .creative, profile: "https://soundcloud.com/{u}"),
        SweepPlatform(name: "Patreon", category: .creative, profile: "https://www.patreon.com/{u}"),
        SweepPlatform(name: "Vimeo", category: .creative, profile: "https://vimeo.com/{u}"),
        SweepPlatform(name: "Flickr", category: .creative, profile: "https://www.flickr.com/people/{u}/"),
        SweepPlatform(name: "itch.io", category: .creative, profile: "https://{u}.itch.io/", allowed: "^[A-Za-z0-9-]+$"),
        SweepPlatform(name: "Medium", category: .creative, profile: "https://medium.com/@{u}", rule: .manual),
        SweepPlatform(name: "Twitch", category: .creative, profile: "https://www.twitch.tv/{u}", rule: .manual),

        SweepPlatform(name: "Steam", category: .gaming, profile: "https://steamcommunity.com/id/{u}", rule: .lacks("The specified profile could not be found")),
        SweepPlatform(name: "Lichess", category: .gaming, profile: "https://lichess.org/@/{u}", probe: "https://lichess.org/api/user/{u}", createdKey: "createdAt"),
        SweepPlatform(name: "Chess.com", category: .gaming, profile: "https://www.chess.com/member/{u}", rule: .manual),

        SweepPlatform(name: "Duolingo", category: .other, profile: "https://www.duolingo.com/profile/{u}", probe: "https://www.duolingo.com/2017-06-30/users?username={u}", rule: .contains("\"id\"")),
        SweepPlatform(name: "Letterboxd", category: .other, profile: "https://letterboxd.com/{u}/", rule: .manual),
        SweepPlatform(name: "Last.fm", category: .other, profile: "https://www.last.fm/user/{u}", rule: .manual)
    ]
}

/// The outcome of checking one username on one site.
nonisolated struct SweepResult: Identifiable, Hashable, Sendable {
    enum Outcome: Hashable, Sendable {
        case found
        case notFound
        /// The site didn't give a clear answer, e.g. it was rate-limited or offline.
        case unclear(String)
        case invalid
        case manual
    }

    let platform: SweepPlatform
    let username: String
    let outcome: Outcome
    let created: Date?
    var id: String { platform.name + "|" + username }
    var profileURL: URL? { platform.url(platform.profile, username) }
}

/// Checks where else a username is registered, as THINKPOL, WhatsMyName, and Sherlock do. A
/// match only means the name is taken; it takes corroboration such as writing style, active hours,
/// or linked profiles to say it's the same person.
nonisolated enum UsernameSweep {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// The name itself, plus the common ways people adapt one name across sites.
    static func variants(of username: String) -> [String] {
        let stripped = username.filter { $0 != "_" && $0 != "-" }
        let withoutDigits = String(username.reversed().drop { $0.isNumber || $0 == "_" || $0 == "-" }.reversed())
        var seen = Set<String>()
        return [username, stripped, withoutDigits].filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    static func sweep(usernames: [String], progress: @escaping @Sendable (SweepResult) async -> Void) async {
        let jobs = usernames.flatMap { name in SweepPlatform.all.map { (platform: $0, username: name) } }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        await withTaskGroup(of: SweepResult.self) { group in
            var next = 0
            // Six at a time keeps the sweep quick without hammering any one site.
            for _ in 0..<min(6, jobs.count) {
                let job = jobs[next]
                next += 1
                group.addTask { await check(job.platform, username: job.username, session: session) }
            }
            for await result in group {
                await progress(result)
                if next < jobs.count, !Task.isCancelled {
                    let job = jobs[next]
                    next += 1
                    group.addTask { await check(job.platform, username: job.username, session: session) }
                }
            }
        }
    }

    static func check(_ platform: SweepPlatform, username: String, session: URLSession) async -> SweepResult {
        if let allowed = platform.allowed, username.range(of: allowed, options: .regularExpression) == nil {
            return SweepResult(platform: platform, username: username, outcome: .invalid, created: nil)
        }
        if platform.rule == .manual {
            return SweepResult(platform: platform, username: username, outcome: .manual, created: nil)
        }
        guard let url = platform.url(platform.probe ?? platform.profile, username) else {
            return SweepResult(platform: platform, username: username, outcome: .invalid, created: nil)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let outcome = outcome(of: platform.rule, status: status, body: String(decoding: data, as: UTF8.self))
            let created = outcome == .found ? platform.createdKey.flatMap { creationDate(in: data, key: $0) } : nil
            return SweepResult(platform: platform, username: username, outcome: outcome, created: created)
        } catch {
            return SweepResult(platform: platform, username: username, outcome: .unclear(error.localizedDescription), created: nil)
        }
    }

    private static func outcome(of rule: SweepPlatform.Rule, status: Int, body: String) -> SweepResult.Outcome {
        if [400, 404, 410].contains(status) {
            return .notFound
        }
        guard status == 200 else {
            return .unclear(String(localized: "Answered \(status)"))
        }
        switch rule {
        case .status: return .found
        case .contains(let text): return body.contains(text) ? .found : .notFound
        case .lacks(let text): return body.contains(text) ? .notFound : .found
        case .manual: return .manual
        }
    }

    /// Reads a creation date given as ISO 8601 text, or seconds or milliseconds since 1970.
    private static func creationDate(in data: Data, key: String) -> Date? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let value = json[key] else { return nil }
        if let number = value as? Double {
            return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1_000 : number)
        }
        guard let text = value as? String else { return nil }
        return (try? Date(text, strategy: .iso8601))
            ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601))
    }

    static func csv(_ results: [SweepResult]) -> String {
        let format = Date.ISO8601FormatStyle()
        var lines = ["username,platform,category,outcome,created_utc,profile"]
        for result in results {
            let outcome = switch result.outcome {
            case .found: "found"
            case .notFound: "not_found"
            case .unclear(let reason): "unclear: \(reason)"
            case .invalid: "not_allowed"
            case .manual: "check_by_hand"
            }
            lines.append([result.username, result.platform.name, result.platform.category.rawValue, outcome, result.created.map(format.format) ?? "", result.profileURL?.absoluteString ?? ""]
                .map(ResearchCache.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}
