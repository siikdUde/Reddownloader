import Foundation

/// One post or comment as the archive first saved it, set against what Reddit shows now.
nonisolated struct RecoveredItem: Identifiable, Hashable, Sendable {
    enum Fate: String, CaseIterable, Identifiable, Sendable {
        case edited
        case deletedByAuthor
        case removed
        case unchanged
        case notCaptured

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .edited: "Edited"
            case .deletedByAuthor: "Deleted by Author"
            case .removed: "Removed by Moderators"
            case .unchanged: "Unchanged"
            case .notCaptured: "Archived After Deletion"
            }
        }

        var systemImage: String {
            switch self {
            case .edited: "pencil.line"
            case .deletedByAuthor: "trash"
            case .removed: "hand.raised"
            case .unchanged: "checkmark.circle"
            case .notCaptured: "eye.slash"
            }
        }

        /// Whether this is something the author or Reddit changed, which is what's worth reading.
        var isChange: Bool {
            switch self {
            case .edited, .deletedByAuthor, .removed: true
            case .unchanged, .notCaptured: false
            }
        }
    }

    /// The full name, e.g. `t1_abc123`.
    let id: String
    let isComment: Bool
    let postID: String
    let subreddit: String
    let created: Date
    /// The text as the archive first saved it, before any later edit or deletion.
    let archivedText: String
    let fate: Fate
    /// The wording Reddit shows now, once fetched for an edited comment.
    var liveText: String?

    var permalink: URL? {
        isComment
            ? URL(string: "https://www.reddit.com/r/\(subreddit)/comments/\(postID)/comment/\(id.dropFirst(3))/")
            : URL(string: "https://www.reddit.com/r/\(subreddit)/comments/\(postID)/")
    }
}

/// One run of words in a comparison: kept, taken out, or added.
nonisolated struct DiffRun: Hashable, Sendable {
    enum Kind: Sendable { case same, removed, added }
    let text: String
    let kind: Kind
}

/// Recovers what an account deleted, and what it changed when editing. The archive saves each
/// post and comment moments after it's written, then looks again later and notes in `_meta`
/// whether it was since edited, deleted by its author, or removed by moderators; that second look
/// is what this reads, so thousands of items can be checked without asking Reddit about each one.
nonisolated enum EditRecovery {
    private static let baseURL = URL(string: "https://arctic-shift.photon-reddit.com/api/")!

    /// The account's archived comments and posts, newest first, each with what became of it.
    static func items(byAuthor author: String, includesPosts: Bool, limit: Int, progress: @escaping @Sendable (String) async -> Void) async throws -> [RecoveredItem] {
        var items = try await page("comments/search", author: author, limit: limit) { count in
            await progress(String(localized: "\(count) archived comments read…"))
        }.compactMap(comment(from:))
        if includesPosts {
            items += try await page("posts/search", author: author, limit: limit) { count in
                await progress(String(localized: "\(count) archived posts read…"))
            }.compactMap(post(from:))
        }
        return items.sorted { $0.created > $1.created }
    }

    private static func comment(from raw: [String: Any]) -> RecoveredItem? {
        guard let comment = ArchiveClient.comment(from: raw) else { return nil }
        let meta = raw["_meta"] as? [String: Any] ?? [:]
        return RecoveredItem(
            id: "t1_" + comment.id,
            isComment: true,
            postID: comment.postID,
            subreddit: comment.subreddit,
            created: comment.created,
            archivedText: comment.body,
            fate: comment.isRemovedText || meta["was_initially_deleted"] as? Bool == true ? .notCaptured : fate(meta: meta)
        )
    }

    private static func post(from raw: [String: Any]) -> RecoveredItem? {
        guard let post = ArchiveClient.post(from: raw) else { return nil }
        let meta = raw["_meta"] as? [String: Any] ?? [:]
        let selftext = raw["selftext"] as? String ?? ""
        let text = selftext.isEmpty || selftext == "[deleted]" || selftext == "[removed]" ? post.title : post.title + "\n\n" + selftext
        var fate = fate(meta: meta)
        if fate == .unchanged, let removedBy = post.removedBy {
            fate = removedBy == "deleted" ? .deletedByAuthor : .removed
        }
        return RecoveredItem(id: "t3_" + post.id, isComment: false, postID: post.id, subreddit: post.subreddit, created: post.created, archivedText: text, fate: fate)
    }

    private static func fate(meta: [String: Any]) -> RecoveredItem.Fate {
        switch meta["removal_type"] as? String {
        case "deleted": .deletedByAuthor
        case .some: .removed
        case nil: meta["is_edited"] as? Bool == true ? .edited : .unchanged
        }
    }

    /// Pages back through the archive by date, as the archive asks, with pauses and retries.
    private static func page(_ path: String, author: String, limit: Int, progress: @escaping @Sendable (Int) async -> Void) async throws -> [[String: Any]] {
        var result: [[String: Any]] = []
        var seen = Set<String>()
        var before: Int?
        while result.count < limit {
            try Task.checkCancellation()
            var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)
            components?.queryItems = [
                URLQueryItem(name: "author", value: author),
                URLQueryItem(name: "limit", value: "100"),
                URLQueryItem(name: "sort", value: "desc")
            ] + (before.map { [URLQueryItem(name: "before", value: String($0))] } ?? [])
            guard let url = components?.url else { break }
            let page = try await fetch(url)
            var added = 0
            for raw in page {
                guard let id = raw["id"] as? String, seen.insert(id).inserted else { continue }
                result.append(raw)
                added += 1
            }
            await progress(result.count)
            guard page.count == 100, let edge = page.last?["created_utc"] as? Double else { break }
            before = added == 0 ? Int(edge) : Int(edge) + 1
            try await Task.sleep(for: .milliseconds(400))
        }
        return Array(result.prefix(limit))
    }

    private static func fetch(_ url: URL) async throws -> [[String: Any]] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        for attempt in 0..<5 {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if (200..<300).contains(status), let items = json?["data"] as? [[String: Any]] {
                return items
            }
            guard status == 429 || status >= 500 || json?["error"] != nil else {
                throw ArchiveClient.Failure.badStatus(status)
            }
            try await Task.sleep(for: .seconds(2 << attempt))
        }
        throw ArchiveClient.Failure.unavailable
    }

    /// The word-by-word changes from `old` to `new`, in reading order.
    static func diff(from old: String, to new: String) -> [DiffRun] {
        let oldWords = words(old)
        let newWords = words(new)
        // Compares the words alone, so a word that gained or lost the space after it, such as
        // the last word before an addition, still counts as kept.
        let changes = newWords.map(trimmed).difference(from: oldWords.map(trimmed))
        var removed = Set<Int>()
        var added = Set<Int>()
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }

        // Walks both texts together: everything not removed from the old text lines up, in
        // order, with everything not added to the new one.
        var runs: [DiffRun] = []
        func append(_ word: String, _ kind: DiffRun.Kind) {
            if let last = runs.last, last.kind == kind {
                runs[runs.count - 1] = DiffRun(text: last.text + word, kind: kind)
            } else {
                runs.append(DiffRun(text: word, kind: kind))
            }
        }
        var i = 0
        var j = 0
        while i < oldWords.count || j < newWords.count {
            if i < oldWords.count, removed.contains(i) {
                append(oldWords[i], .removed)
                i += 1
            } else if j < newWords.count, added.contains(j) {
                append(newWords[j], .added)
                j += 1
            } else if i < oldWords.count {
                // The new text's copy, so spacing follows what's there now.
                append(j < newWords.count ? newWords[j] : oldWords[i], .same)
                i += 1
                j += 1
            } else {
                j += 1
            }
        }
        return runs
    }

    /// The archived markdown as Reddit's page would show it, so formatting characters and escaped
    /// symbols aren't mistaken for edits when compared with the live page's text.
    static func plain(_ markdown: String) -> String {
        let unescaped = markdown
            .replacing("&gt;", with: ">")
            .replacing("&lt;", with: "<")
            .replacing("&amp;", with: "&")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let rendered = try? AttributedString(markdown: unescaped, options: options) else { return unescaped }
        return String(rendered.characters)
    }

    static func csv(_ items: [RecoveredItem]) -> String {
        let format = Date.ISO8601FormatStyle()
        var lines = ["id,type,fate,created_utc,subreddit,permalink,archived_text,live_text"]
        for item in items {
            lines.append([
                item.id,
                item.isComment ? "comment" : "post",
                item.fate.rawValue,
                format.format(item.created),
                item.subreddit,
                item.permalink?.absoluteString ?? "",
                item.archivedText,
                item.liveText ?? ""
            ].map(ResearchCache.csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    /// Words with the space after each, so joining runs gives the text back.
    private static func words(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character.isWhitespace {
                words.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            words.append(current)
        }
        return words
    }

    private static func trimmed(_ word: String) -> String {
        word.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
