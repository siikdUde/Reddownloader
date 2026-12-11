import Foundation

/// Arranges a job's files into subfolders using hard links: each file appears in its group's
/// folder without being copied, so it takes no extra space and the originals stay put.
nonisolated enum FileOrganizer {
    struct Result: Sendable {
        let folder: URL
        let linked: Int
        let copied: Int
        let skipped: Int
    }

    /// How many files each group would get, biggest first.
    static func preview(_ items: [ExportItem], grouping: OrganizeGrouping) -> [(group: String, files: Int)] {
        var tally: [String: Int] = [:]
        for item in items where !item.files.isEmpty {
            tally[grouping.group(for: item), default: 0] += item.files.count
        }
        return tally.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }

    @concurrent
    static func organize(_ items: [ExportItem], grouping: OrganizeGrouping, in jobFolder: URL, progress: @Sendable (Int, Int) async -> Void) async throws -> Result {
        let manager = FileManager.default
        let root = jobFolder.appending(path: grouping.folderName, directoryHint: .isDirectory)
        let total = items.reduce(0) { $0 + $1.files.count }
        var done = 0
        var linked = 0
        var copied = 0
        var skipped = 0

        for item in items where !item.files.isEmpty {
            try Task.checkCancellation()
            let folder = root.appending(path: FolderNaming.sanitize(grouping.group(for: item)), directoryHint: .isDirectory)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in item.files {
                let destination = folder.appending(path: file.lastPathComponent)
                if manager.fileExists(atPath: destination.path(percentEncoded: false)) {
                    skipped += 1
                } else if (try? manager.linkItem(at: file, to: destination)) != nil {
                    linked += 1
                } else {
                    // Hard links can fail on some file systems; a copy still gets the job done.
                    try manager.copyItem(at: file, to: destination)
                    copied += 1
                }
                done += 1
                if done % 20 == 0 || done == total {
                    await progress(done, total)
                }
            }
        }
        return Result(folder: root, linked: linked, copied: copied, skipped: skipped)
    }
}
