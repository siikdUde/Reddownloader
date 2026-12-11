import Foundation

nonisolated enum LinkStatus: Hashable, Sendable {
    case pending
    case working
    /// `saved` were downloaded now, `existing` were already on disk from an earlier run,
    /// `skipped` were too small, not media, or failed individually, `duplicates` matched a file
    /// saved earlier in the run, and `recovered` of the saved files came from the Wayback Machine.
    case finished(saved: Int, existing: Int, skipped: Int, duplicates: Int = 0, recovered: Int = 0)
    case noImages
    case failed(String)
    case cancelled
    /// Left out of the download, e.g. a deleted Reddit post when those aren't included.
    case excluded

    /// Whether a retry might help: the link failed or never finished.
    var isRetryable: Bool {
        switch self {
        case .failed, .cancelled, .pending, .working: true
        case .finished, .noImages, .excluded: false
        }
    }
}
