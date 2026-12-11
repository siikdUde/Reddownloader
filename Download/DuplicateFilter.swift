import CryptoKit
import Foundation

/// Remembers the content of every file saved in one run, so the same image posted to several
/// subreddits, or reposted later, is only saved once.
actor DuplicateFilter {
    private var seen = Set<SHA256Digest>()

    /// Returns `true` the first time some content is seen and `false` for every copy after that.
    func isNew(_ data: Data) -> Bool {
        seen.insert(SHA256.hash(data: data)).inserted
    }

    /// Same as ``isNew(_:)`` for a file on disk, such as a merged video.
    func isNew(fileAt url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return true }
        return isNew(data)
    }
}
