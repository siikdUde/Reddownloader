import Foundation

/// A download that has finished, kept for the sidebar so its folder is one click away.
nonisolated struct FinishedJob: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    let title: String
    let isReddit: Bool
    let folder: URL
    let filesSaved: Int
    let bytesSaved: Int64
    let failedCount: Int
    let date: Date
}

extension FinishedJob {
    /// The job's folder as it is now. On iOS the app's container moves when the app is updated,
    /// so folders inside Documents are found again by their path within it.
    var currentFolder: URL {
        #if os(iOS)
        if !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)),
           let index = folder.pathComponents.lastIndex(of: "Documents") {
            let relative = folder.pathComponents[(index + 1)...].joined(separator: "/")
            return URL.documentsDirectory.appending(path: relative, directoryHint: .isDirectory)
        }
        #endif
        return folder
    }
}
