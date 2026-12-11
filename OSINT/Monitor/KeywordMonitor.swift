import Foundation
import Observation
import UserNotifications

/// What to watch for: a word or phrase in chosen subreddits.
nonisolated struct MonitorRule: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var term: String
    var subreddits: [String]
    var watchesPosts = true
    var watchesComments = true
    var isEnabled = true
    var lastChecked: Date?
}

/// One new post or comment that matched a rule.
nonisolated struct MonitorHit: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let ruleID: UUID
    let isComment: Bool
    let author: String
    let subreddit: String
    let date: Date
    let text: String
    let url: URL?
    var isUnread = true
}

/// Checks the Reddit archive for new posts and comments that mention watched terms, on a
/// schedule while the app runs, and posts a notification for each batch of new matches. Keeps
/// running after its panel closes.
@Observable
final class KeywordMonitor {
    static let shared = KeywordMonitor()

    private(set) var rules: [MonitorRule] = []
    private(set) var hits: [MonitorHit] = []
    private(set) var isChecking = false
    private(set) var lastRun: Date?
    private(set) var lastError: String?
    var intervalMinutes = 30 {
        didSet { save(); if isRunning { start() } }
    }
    private(set) var isRunning = false

    @ObservationIgnored private var loop: Task<Void, Never>?

    private struct Stored: Codable {
        var rules: [MonitorRule]
        var hits: [MonitorHit]
        var intervalMinutes: Int
        var isRunning: Bool
    }

    private static let fileName = "monitor.json"
    /// Old matches are trimmed so the file stays small.
    private static let hitLimit = 2_000

    private init() {
        if let stored = ResearchCache.load(Stored.self, from: Self.fileName) {
            rules = stored.rules
            hits = stored.hits
            intervalMinutes = stored.intervalMinutes
            if stored.isRunning { start() }
        }
    }

    var unreadCount: Int { hits.count(where: \.isUnread) }

    // MARK: - Rules

    func add(_ rule: MonitorRule) {
        rules.append(rule)
        save()
    }

    func update(_ rule: MonitorRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        save()
    }

    func remove(_ id: MonitorRule.ID) {
        rules.removeAll { $0.id == id }
        hits.removeAll { $0.ruleID == id }
        save()
    }

    func markAllRead() {
        for index in hits.indices { hits[index].isUnread = false }
        save()
    }

    func clearHits() {
        hits = []
        save()
    }

    // MARK: - Running

    func start() {
        loop?.cancel()
        isRunning = true
        save()
        Task { await DownloadNotifier.requestAuthorization() }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkNow()
                let minutes = self?.intervalMinutes ?? 30
                try? await Task.sleep(for: .seconds(Double(minutes) * 60))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        isRunning = false
        save()
    }

    /// Checks every enabled rule once.
    func checkNow() async {
        guard !isChecking else { return }
        isChecking = true
        lastError = nil
        var found: [MonitorHit] = []
        let known = Set(hits.map(\.id))

        for rule in rules where rule.isEnabled {
            // A new rule looks back a day; after that, only since the last check.
            let since = rule.lastChecked ?? Date.now.addingTimeInterval(-86_400)
            let after = String(Int(since.timeIntervalSince1970))
            let places = rule.subreddits.isEmpty ? [""] : rule.subreddits
            do {
                for place in places {
                    var query = [URLQueryItem(name: "after", value: after)]
                    if !place.isEmpty { query.append(URLQueryItem(name: "subreddit", value: place)) }
                    if rule.watchesPosts {
                        let posts = try await ArchiveClient.posts(matching: query + [URLQueryItem(name: "title", value: rule.term)], limit: 200) { _ in }
                        found += posts.map { MonitorHit(id: "p\($0.id)", ruleID: rule.id, isComment: false, author: $0.author, subreddit: $0.subreddit, date: $0.created, text: $0.title, url: $0.permalink) }
                    }
                    if rule.watchesComments {
                        let comments = try await ArchiveClient.comments(matching: query + [URLQueryItem(name: "body", value: rule.term)], limit: 200) { _ in }
                        found += comments.map { MonitorHit(id: "c\($0.id)", ruleID: rule.id, isComment: true, author: $0.author, subreddit: $0.subreddit, date: $0.created, text: $0.body, url: $0.permalink) }
                    }
                }
                if let index = rules.firstIndex(where: { $0.id == rule.id }) {
                    rules[index].lastChecked = .now
                }
            } catch {
                lastError = error.localizedDescription
            }
        }

        let fresh = found.filter { !known.contains($0.id) }
        var seen = Set<String>()
        let unique = fresh.filter { seen.insert($0.id).inserted }
        hits = Array((unique + hits).sorted { $0.date > $1.date }.prefix(Self.hitLimit))
        lastRun = .now
        isChecking = false
        save()
        if !unique.isEmpty {
            await notify(unique)
        }
    }

    private func notify(_ new: [MonitorHit]) async {
        let content = UNMutableNotificationContent()
        let terms = Set(new.compactMap { hit in rules.first { $0.id == hit.ruleID }?.term })
        content.title = String(localized: "\(new.count) new mentions")
        content.body = terms.sorted().map { "“\($0)”" }.joined(separator: ", ") + (new.first.map { " — u/\($0.author) in r/\($0.subreddit)" } ?? "")
        content.sound = .default
        let request = UNNotificationRequest(identifier: "monitor-\(UUID().uuidString)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func save() {
        ResearchCache.save(Stored(rules: rules, hits: hits, intervalMinutes: intervalMinutes, isRunning: isRunning), to: Self.fileName)
    }
}
