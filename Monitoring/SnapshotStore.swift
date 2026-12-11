import Foundation

/// Saves a snapshot of each profile when it's opened and compares it with the one before.
/// Snapshots live in the app's Application Support folder, one small JSON file per user.
nonisolated enum SnapshotStore {
    private static let historyLimit = 60

    /// Separate sets of snapshots, so quick background checks never overwrite the full ones
    /// taken when a profile is opened.
    enum Namespace: String, Sendable {
        case opened = "Snapshots"
        case watchtower = "Watchtower"
    }

    static func folder(_ namespace: Namespace) -> URL {
        URL.applicationSupportDirectory.appending(path: namespace.rawValue, directoryHint: .isDirectory)
    }

    private static func file(for username: String, in namespace: Namespace) -> URL {
        folder(namespace).appending(path: FolderNaming.sanitize(username.lowercased()) + ".json")
    }

    /// Compares `profile` with its last snapshot, then saves it as the new one.
    @concurrent
    static func record(_ profile: RedditProfile, in namespace: Namespace = .opened) async -> ProfileChangeReport {
        let previous = load(profile.username, from: namespace)
        var current = ProfileSnapshot(profile: profile)
        let draft = ProfileChangeReport(previous: previous, current: current)

        let check = ProfileSnapshot.Check(date: current.date, total: current.posts.count, new: draft.newPosts.count, takenDown: draft.takenDown.count)
        current.checks = Array(((previous?.checks ?? []) + [check]).suffix(historyLimit))
        save(current, in: namespace)
        return ProfileChangeReport(previous: previous, current: current)
    }

    static func load(_ username: String, from namespace: Namespace = .opened) -> ProfileSnapshot? {
        guard let data = try? Data(contentsOf: file(for: username, in: namespace)) else { return nil }
        return try? JSONDecoder().decode(ProfileSnapshot.self, from: data)
    }

    /// Every saved snapshot in a namespace, for searching across users.
    @concurrent
    static func all(in namespace: Namespace = .opened) async -> [ProfileSnapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(namespace), includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(ProfileSnapshot.self, from: Data(contentsOf: $0)) }
            .sorted { $0.username.localizedStandardCompare($1.username) == .orderedAscending }
    }

    private static func save(_ snapshot: ProfileSnapshot, in namespace: Namespace) {
        do {
            try FileManager.default.createDirectory(at: folder(namespace), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: file(for: snapshot.username, in: namespace), options: .atomic)
        } catch {
            // A missed snapshot only means the next visit compares against an older one.
        }
    }
}
