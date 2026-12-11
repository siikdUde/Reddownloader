import Foundation

/// Remembers the chosen output folder between launches as a bookmark, which keeps the
/// permission the user granted when picking it.
nonisolated enum OutputFolderStore {
    private static let key = "outputFolderBookmark"

    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif

    static func load() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolutionOptions, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        if isStale {
            save(url)
        }
        return url
    }

    /// Saves `url`, or forgets the folder when it's `nil`.
    static func save(_ url: URL?) {
        guard let url, let data = try? url.bookmarkData(options: creationOptions) else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        UserDefaults.standard.set(data, forKey: key)
    }
}
