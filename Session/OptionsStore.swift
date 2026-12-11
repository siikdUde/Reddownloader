import Foundation

/// Keeps download options between launches. Filters that only make sense for one job, such as
/// chosen subreddits and date ranges, start fresh each time.
nonisolated enum OptionsStore {
    private static let optionsKey = "downloadOptions"
    static let scansArchiveKey = "scansArchive"
    static let scansCommentsKey = "scansComments"

    static func loadOptions() -> DownloadOptions {
        guard let data = UserDefaults.standard.data(forKey: optionsKey),
              var options = try? JSONDecoder().decode(DownloadOptions.self, from: data) else {
            return DownloadOptions()
        }
        options.subreddits = []
        options.limitsDates = false
        return options
    }

    static func save(_ options: DownloadOptions) {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: optionsKey)
        }
    }

    static func bool(forKey key: String, default defaultValue: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
    }
}
