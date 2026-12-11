import Foundation

/// Keeps the list of finished downloads between launches, in Application Support.
nonisolated enum JobHistoryStore {
    /// Older entries are dropped so the sidebar and the file stay small.
    static let limit = 100

    private static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "History.json")
    }

    static func load() -> [FinishedJob] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([FinishedJob].self, from: data)) ?? []
    }

    static func save(_ jobs: [FinishedJob]) {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Array(jobs.prefix(limit)))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // History is a convenience; losing it isn't worth interrupting the user.
        }
    }
}
