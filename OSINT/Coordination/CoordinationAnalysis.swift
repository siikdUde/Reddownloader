import Foundation

/// Signs that two accounts act together, as studied in research on coordinated inauthentic
/// behavior: the same titles, posts to the same place within minutes of each other, and the same
/// images. Any one can be coincidence; several together are worth a closer look.
nonisolated struct CoordinationAnalysis: Sendable {
    struct Settings: Hashable, Sendable {
        /// Posts to the same subreddit this close together count as in sync.
        var syncWindowMinutes = 10.0
        /// The same title within this many hours counts as copy-pasted.
        var titleWindowHours = 72.0
        var comparesImages = true
    }

    struct SharedTitle: Hashable, Sendable {
        let title: String
        let firstDate: Date?
        let secondDate: Date?
    }

    struct SyncedPost: Hashable, Sendable {
        let subreddit: String
        let first: Date
        let second: Date
    }

    struct SharedImage: Hashable, Sendable {
        let first: URL
        let second: URL
        let distance: Int
    }

    struct Pair: Identifiable, Sendable {
        let first: String
        let second: String
        var titles: [SharedTitle] = []
        var synced: [SyncedPost] = []
        var images: [SharedImage] = []
        var sharedCommunities = 0

        var id: String { "\(first)|\(second)" }

        /// Copy-pasted titles and shared images weigh most; in-sync posts in busy places happen by chance.
        var score: Double {
            Double(titles.count) * 3 + Double(images.count) * 3 + Double(synced.count) * 1.5 + Double(sharedCommunities) * 0.1
        }

        var level: IntelConfidence {
            score >= 15 ? .high : score >= 6 ? .medium : .low
        }
    }

    let accounts: [String]
    let pairs: [Pair]
    /// Groups of accounts linked by medium or strong pairs.
    let clusters: [[String]]

    // MARK: - Building

    @concurrent
    static func run(
        snapshots: [ProfileSnapshot],
        imageFolders: [String: URL],
        settings: Settings,
        progress: @escaping @Sendable (String, Double) async -> Void
    ) async -> CoordinationAnalysis {
        let accounts = snapshots.map { $0.username.lowercased() }.sorted()
        var pairs: [String: Pair] = [:]
        func key(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }
        func update(_ a: String, _ b: String, _ change: (inout Pair) -> Void) {
            guard a != b else { return }
            let k = key(a, b)
            var pair = pairs[k] ?? Pair(first: min(a, b), second: max(a, b))
            change(&pair)
            pairs[k] = pair
        }

        await progress(String(localized: "Comparing titles"), 0.05)
        // Copy-pasted titles.
        var byTitle: [String: [(user: String, date: Date?, title: String)]] = [:]
        for snapshot in snapshots {
            for post in snapshot.posts where !post.isComment {
                let normalized = normalize(post.title)
                guard normalized.count >= 12 else { continue }
                byTitle[normalized, default: []].append((snapshot.username.lowercased(), post.created, post.title))
            }
        }
        for entries in byTitle.values where Set(entries.map(\.user)).count > 1 {
            for (index, a) in entries.enumerated() {
                for b in entries[(index + 1)...] where a.user != b.user {
                    if let da = a.date, let db = b.date, abs(da.timeIntervalSince(db)) > settings.titleWindowHours * 3600 { continue }
                    update(a.user, b.user) { $0.titles.append(SharedTitle(title: a.title, firstDate: a.date, secondDate: b.date)) }
                }
            }
        }

        await progress(String(localized: "Looking for posts in sync"), 0.25)
        // Posts to the same subreddit within minutes of each other.
        var bySubreddit: [String: [(user: String, date: Date)]] = [:]
        var communities: [String: Set<String>] = [:]
        for snapshot in snapshots {
            let user = snapshot.username.lowercased()
            for post in snapshot.posts {
                communities[user, default: []].insert(post.subreddit.lowercased())
                if let date = post.created {
                    bySubreddit[post.subreddit.lowercased(), default: []].append((user, date))
                }
            }
        }
        let window = settings.syncWindowMinutes * 60
        for (subreddit, events) in bySubreddit {
            let sorted = events.sorted { $0.date < $1.date }
            for (index, event) in sorted.enumerated() {
                var next = index + 1
                while next < sorted.count, sorted[next].date.timeIntervalSince(event.date) <= window {
                    let other = sorted[next]
                    if other.user != event.user {
                        // Busy communities can produce thousands; a sample is enough evidence.
                        update(event.user, other.user) { pair in
                            if pair.synced.count < 300 { pair.synced.append(SyncedPost(subreddit: subreddit, first: event.date, second: other.date)) }
                        }
                    }
                    next += 1
                }
            }
        }
        for (index, a) in accounts.enumerated() {
            for b in accounts[(index + 1)...] {
                let shared = (communities[a] ?? []).intersection(communities[b] ?? []).count
                if shared > 0, pairs[key(a, b)] != nil {
                    update(a, b) { $0.sharedCommunities = shared }
                }
            }
        }

        if settings.comparesImages {
            // Near-identical images across different accounts' downloads.
            var hashes: [(user: String, file: URL, hash: UInt64)] = []
            let folders = imageFolders.filter { accounts.contains($0.key) }
            for (offset, (user, folder)) in folders.sorted(by: { $0.key < $1.key }).enumerated() {
                if Task.isCancelled { break }
                await progress(String(localized: "Fingerprinting images of u/\(user)"), 0.4 + 0.5 * Double(offset) / Double(max(folders.count, 1)))
                for (file, hash) in fingerprints(in: folder) {
                    hashes.append((user, file, hash))
                }
            }
            await progress(String(localized: "Matching images"), 0.92)
            for (index, a) in hashes.enumerated() {
                for b in hashes[(index + 1)...] where a.user != b.user {
                    let distance = (a.hash ^ b.hash).nonzeroBitCount
                    if distance <= 6 {
                        update(a.user, b.user) { $0.images.append(SharedImage(first: a.file, second: b.file, distance: distance)) }
                    }
                }
            }
        }

        let ranked = pairs.values.filter { $0.score >= 2 }.sorted { $0.score > $1.score }
        return CoordinationAnalysis(accounts: accounts, pairs: ranked, clusters: clusters(from: ranked))
    }

    /// Lowercase letters and digits only, so punctuation and spacing tricks don't hide a copy.
    static func normalize(_ title: String) -> String {
        title.lowercased()
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
            .map(String.init).joined()
            .split(separator: " ").joined(separator: " ")
    }

    /// Image hashes for a folder, cached beside the images and refreshed when files change.
    static func fingerprints(in folder: URL) -> [(URL, UInt64)] {
        let cacheURL = folder.appending(path: ".reddownloader-dhash.json")
        var cache = (try? JSONDecoder().decode([String: UInt64].self, from: Data(contentsOf: cacheURL))) ?? [:]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ImageFingerprint.imageExtensions.contains($0.pathExtension.lowercased()) }
        var result: [(URL, UInt64)] = []
        var changed = false
        for file in files {
            let name = file.lastPathComponent
            if let hash = cache[name] {
                result.append((file, hash))
            } else if let hash = ImageFingerprint.differenceHash(of: file) {
                cache[name] = hash
                result.append((file, hash))
                changed = true
            }
        }
        if changed {
            try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
        }
        // Blank and single-color images all hash alike, so they're left out.
        return result.filter { $0.1 != 0 && $0.1 != .max }
    }

    private static func clusters(from pairs: [Pair]) -> [[String]] {
        var parent: [String: String] = [:]
        func find(_ x: String) -> String {
            var root = x
            while let next = parent[root], next != root { root = next }
            return root
        }
        for pair in pairs where pair.level >= .medium {
            parent[pair.first] = parent[pair.first] ?? pair.first
            parent[pair.second] = parent[pair.second] ?? pair.second
            parent[find(pair.first)] = find(pair.second)
        }
        let groups = Dictionary(grouping: parent.keys, by: find).values.map { $0.sorted() }
        return groups.filter { $0.count > 1 }.sorted { $0.count > $1.count }
    }

    func csv() -> String {
        var lines = ["account_a,account_b,score,level,shared_titles,synced_posts,shared_images,shared_communities"]
        for pair in pairs {
            lines.append("\(pair.first),\(pair.second),\(pair.score.formatted(.number.precision(.fractionLength(1)).grouping(.never))),\(String(localized: pair.level.title)),\(pair.titles.count),\(pair.synced.count),\(pair.images.count),\(pair.sharedCommunities)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
