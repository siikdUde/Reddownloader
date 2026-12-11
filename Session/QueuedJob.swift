import Foundation

/// A CSV file or Reddit user waiting to be downloaded after the current job.
nonisolated struct QueuedJob: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case csv(URL)
        case reddit(username: String, scansArchive: Bool, scansComments: Bool)
    }

    let id = UUID()
    let source: Source

    var title: String {
        switch source {
        case .csv(let url): url.lastPathComponent
        case .reddit(let username, _, _): "u/\(username)"
        }
    }

    /// Identifies the same CSV or user regardless of options, for skipping duplicates.
    var key: String {
        switch source {
        case .csv(let url): url.standardizedFileURL.path(percentEncoded: false)
        case .reddit(let username, _, _): "u/" + username.lowercased()
        }
    }

    var systemImage: String {
        switch source {
        case .csv: "tablecells"
        case .reddit: "person.crop.circle"
        }
    }
}
