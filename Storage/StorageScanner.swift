import Foundation

/// How much space one job folder takes.
nonisolated struct FolderUsage: Identifiable, Sendable {
    let folder: URL
    var images = 0
    var videos = 0
    var other = 0
    var imageBytes: Int64 = 0
    var videoBytes: Int64 = 0
    var otherBytes: Int64 = 0
    var newest: Date?

    var id: URL { folder }
    var name: String { folder.lastPathComponent }
    var files: Int { images + videos + other }
    var bytes: Int64 { imageBytes + videoBytes + otherBytes }
}

/// Files with identical contents. The first is the one kept.
nonisolated struct DuplicateGroup: Identifiable, Sendable {
    let hash: String
    let bytes: Int64
    let files: [URL]

    var id: String { hash }
    var keep: URL { files[0] }
    var extras: ArraySlice<URL> { files.dropFirst() }
    var reclaimable: Int64 { bytes * Int64(files.count - 1) }
}

nonisolated struct StorageReport: Sendable {
    let root: URL
    let folders: [FolderUsage]
    let duplicates: [DuplicateGroup]

    var totalBytes: Int64 { folders.reduce(0) { $0 + $1.bytes } }
    var totalFiles: Int { folders.reduce(0) { $0 + $1.files } }
    var reclaimable: Int64 { duplicates.reduce(0) { $0 + $1.reclaimable } }
}

/// Measures every job folder in the output folder and finds byte-for-byte duplicate media
/// across all of them. Hard links (which the Organizer and Renamer make) share their data, so
/// they're never reported as duplicates.
nonisolated enum StorageScanner {
    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .fileResourceIdentifierKey]

    @concurrent
    static func scan(_ root: URL, findsDuplicates: Bool, progress: @escaping @Sendable (String, Int, Int) async -> Void) async throws -> StorageReport {
        let manager = FileManager.default
        let children = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        let folders = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

        var usages: [FolderUsage] = []
        // Media files by size, with one entry per distinct piece of data.
        var bySize: [Int64: [URL]] = [:]
        var seenData = Set<AnyHashableSendable>()

        for (offset, folder) in folders.enumerated() {
            try Task.checkCancellation()
            await progress(String(localized: "Measuring \(folder.lastPathComponent)"), offset, folders.count)
            let usage = measure(folder, findsDuplicates: findsDuplicates, bySize: &bySize, seenData: &seenData)
            usages.append(usage)
        }

        var duplicates: [DuplicateGroup] = []
        if findsDuplicates {
            let candidates = bySize.filter { $0.value.count > 1 }
            let total = candidates.values.reduce(0) { $0 + $1.count }
            var hashed = 0
            for (size, files) in candidates {
                var byHash: [String: [URL]] = [:]
                for file in files {
                    try Task.checkCancellation()
                    if let hash = try? EvidenceHasher.sha256(of: file) {
                        byHash[hash, default: []].append(file)
                    }
                    hashed += 1
                    await progress(String(localized: "Comparing possible duplicates"), hashed, total)
                }
                for (hash, matches) in byHash where matches.count > 1 {
                    // The oldest copy is kept; it's most likely the original download.
                    let ordered = matches.sorted { modified($0) < modified($1) }
                    duplicates.append(DuplicateGroup(hash: hash, bytes: size, files: ordered))
                }
            }
        }

        return StorageReport(
            root: root,
            folders: usages.sorted { $0.bytes > $1.bytes },
            duplicates: duplicates.sorted { $0.reclaimable > $1.reclaimable }
        )
    }

    /// Tallies one folder's files and, for duplicate finding, files its media by size.
    private static func measure(_ folder: URL, findsDuplicates: Bool, bySize: inout [Int64: [URL]], seenData: inout Set<AnyHashableSendable>) -> FolderUsage {
        var usage = FolderUsage(folder: folder)
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return usage }
        let checksDuplicates = findsDuplicates && folder.lastPathComponent != EvidencePackager.packagesFolderName
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            let size = Int64(values.fileSize ?? 0)
            let isImage = ImageFingerprint.imageExtensions.contains(file.pathExtension.lowercased())
            let isVideo = LocalImageLoader.isVideo(file)
            if isImage {
                usage.images += 1
                usage.imageBytes += size
            } else if isVideo {
                usage.videos += 1
                usage.videoBytes += size
            } else {
                usage.other += 1
                usage.otherBytes += size
            }
            if let modified = values.contentModificationDate, modified > (usage.newest ?? .distantPast) {
                usage.newest = modified
            }
            guard checksDuplicates, isImage || isVideo, size > 0 else { continue }
            // A second name for data already seen is a hard link, not a duplicate.
            if let identifier = values.fileResourceIdentifier {
                guard seenData.insert(AnyHashableSendable(identifier)).inserted else { continue }
            }
            bySize[size, default: []].append(file)
        }
        return usage
    }

    private static func modified(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantFuture
    }

    /// Moves the files to the Trash, returning those that couldn't be moved.
    static func trash(_ files: [URL]) -> [URL] {
        files.filter { file in
            (try? FileManager.default.trashItem(at: file, resultingItemURL: nil)) == nil
        }
    }
}

/// A file resource identifier is an opaque object; this wraps it so it can sit in a set.
nonisolated struct AnyHashableSendable: Hashable, @unchecked Sendable {
    private let value: AnyHashable

    init(_ object: any NSCopying & NSSecureCoding & NSObjectProtocol) {
        value = AnyHashable(object as! NSObject)
    }
}
