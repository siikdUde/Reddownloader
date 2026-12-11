import Foundation

/// Reads posts and comments from PullPush (api.pullpush.io), a free continuation of Pushshift.
/// Its answers match the shapes Arctic Shift uses, so the same parsers turn them into
/// `ArchivedComment` and `ArchivedPost`.
enum PullPushClient {
    private static let baseURL = "https://api.pullpush.io/reddit/search/"
    private static let pageSize = 100

    static func comments(byAuthor author: String, limit: Int, progress: @escaping @Sendable (Int) async -> Void) async throws -> [ArchivedComment] {
        try await page("comment", query: [URLQueryItem(name: "author", value: author)], limit: limit, progress: progress, transform: ArchiveClient.comment(from:))
    }

    static func comments(matching query: [URLQueryItem], limit: Int, progress: @escaping @Sendable (Int) async -> Void) async throws -> [ArchivedComment] {
        try await page("comment", query: translated(query, body: true), limit: limit, progress: progress, transform: ArchiveClient.comment(from:))
    }

    static func posts(matching query: [URLQueryItem], limit: Int, progress: @escaping @Sendable (Int) async -> Void) async throws -> [ArchivedPost] {
        try await page("submission", query: translated(query, body: false), limit: limit, progress: progress, transform: ArchiveClient.post(from:))
    }

    /// Arctic Shift's `title` and `body` filters are `q` here.
    private static func translated(_ query: [URLQueryItem], body: Bool) -> [URLQueryItem] {
        query.map { item in
            item.name == "title" || item.name == "body" ? URLQueryItem(name: "q", value: item.value) : item
        }
    }

    private static func page<Item: Identifiable>(
        _ kind: String,
        query: [URLQueryItem],
        limit: Int,
        progress: @escaping @Sendable (Int) async -> Void,
        transform: ([String: Any]) -> Item?
    ) async throws -> [Item] where Item.ID == String {
        var result: [Item] = []
        var seen = Set<String>()
        var before: Int?
        while result.count < limit {
            try Task.checkCancellation()
            var components = URLComponents(string: baseURL + kind + "/")
            components?.queryItems = query.filter { $0.name != "before" || before == nil }
                + [URLQueryItem(name: "size", value: String(pageSize)), URLQueryItem(name: "sort", value: "desc")]
                + (before.map { [URLQueryItem(name: "before", value: String($0))] } ?? [])
            guard let url = components?.url else { break }
            let items = try await fetch(url)
            var added = 0
            for raw in items {
                guard let item = transform(raw), seen.insert(item.id).inserted else { continue }
                result.append(item)
                added += 1
            }
            await progress(result.count)
            guard items.count >= pageSize / 2, added > 0, let oldest = items.last?["created_utc"] as? Double else { break }
            before = Int(oldest)
            try await Task.sleep(for: .milliseconds(600))
        }
        return Array(result.prefix(limit))
    }

    private static func fetch(_ url: URL) async throws -> [[String: Any]] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        if let (data, response) = try? await URLSession.shared.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200,
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let items = object["data"] as? [[String: Any]] {
            return items
        }
        // PullPush sometimes puts a browser check in front of its API; the app respects that
        // and reports the archive as unavailable rather than trying to get around it.
        throw WebArchiveClient.Failure.unavailable(RedditArchiveSource.pullPush.title)
    }
}

/// Reads from whichever Reddit archives are chosen and merges what they hold, remembering which
/// archive had each item.
enum RedditArchives {
    struct Merged<Item: Identifiable & Sendable>: Sendable where Item.ID == String {
        let items: [Item]
        /// For each archive, the IDs it held.
        let holdings: [RedditArchiveSource: Set<String>]
        let failures: [RedditArchiveSource: String]

        /// Items only one archive had.
        func unique(to source: RedditArchiveSource) -> Int {
            let mine = holdings[source] ?? []
            let others = holdings.filter { $0.key != source }.values.reduce(Set<String>()) { $0.union($1) }
            return mine.subtracting(others).count
        }
    }

    static func comments(byAuthor author: String, from sources: [RedditArchiveSource], limit: Int, progress: @escaping @Sendable (String) async -> Void) async -> Merged<ArchivedComment> {
        await merge(sources) { source in
            switch source {
            case .arcticShift:
                try await ArchiveClient.comments(byAuthor: author, limit: limit) { await progress("\(source.title): \($0)") }
            case .pullPush:
                try await PullPushClient.comments(byAuthor: author, limit: limit) { await progress("\(source.title): \($0)") }
            }
        }
    }

    static func comments(matching query: [URLQueryItem], from sources: [RedditArchiveSource], limit: Int, progress: @escaping @Sendable (String) async -> Void) async -> Merged<ArchivedComment> {
        await merge(sources) { source in
            switch source {
            case .arcticShift:
                try await ArchiveClient.comments(matching: query, limit: limit) { await progress("\(source.title): \($0)") }
            case .pullPush:
                try await PullPushClient.comments(matching: query, limit: limit) { await progress("\(source.title): \($0)") }
            }
        }
    }

    static func posts(matching query: [URLQueryItem], from sources: [RedditArchiveSource], limit: Int, progress: @escaping @Sendable (String) async -> Void) async -> Merged<ArchivedPost> {
        await merge(sources) { source in
            switch source {
            case .arcticShift:
                try await ArchiveClient.posts(matching: query, limit: limit) { await progress("\(source.title): \($0)") }
            case .pullPush:
                try await PullPushClient.posts(matching: query, limit: limit) { await progress("\(source.title): \($0)") }
            }
        }
    }

    /// Reads each archive in turn (they're free services, so never in parallel) and merges by
    /// ID. The first archive's copy wins when both have an item, unless its text was already
    /// gone and the other's wasn't.
    private static func merge<Item: Identifiable & Sendable>(
        _ sources: [RedditArchiveSource],
        read: (RedditArchiveSource) async throws -> [Item]
    ) async -> Merged<Item> where Item.ID == String {
        var byID: [String: Item] = [:]
        var order: [String] = []
        var holdings: [RedditArchiveSource: Set<String>] = [:]
        var failures: [RedditArchiveSource: String] = [:]
        for source in sources {
            do {
                let items = try await read(source)
                holdings[source] = Set(items.map(\.id))
                for item in items {
                    if let existing = byID[item.id] {
                        if let old = existing as? ArchivedComment, let new = item as? ArchivedComment, old.isRemovedText, !new.isRemovedText {
                            byID[item.id] = item
                        }
                    } else {
                        byID[item.id] = item
                        order.append(item.id)
                    }
                }
            } catch is CancellationError {
                break
            } catch {
                failures[source] = error.localizedDescription
            }
        }
        return Merged(items: order.compactMap { byID[$0] }, holdings: holdings, failures: failures)
    }
}
