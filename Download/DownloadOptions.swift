import Foundation

nonisolated struct DownloadOptions: Hashable, Codable, Sendable {
    var scope = ExtractionScope.allImages

    /// Also look for image URLs embedded in inline scripts and JSON, which helps
    /// with pages that build their galleries in JavaScript.
    var scanScripts = false

    /// Images smaller than this are treated as icons or tracking pixels and skipped.
    var minimumImageBytes = 5_000

    /// How many posts are processed at the same time.
    var concurrentPosts = 6

    /// How many Reddit post pages are rendered at the same time. Higher is faster but more
    /// likely to make Reddit slow down or block requests for a while.
    var redditPagesAtOnce = 2

    /// For Reddit profiles, also download posts that are deleted, removed, or hidden from the profile.
    var includeHiddenPosts = true

    /// Also save videos and animations from v.redd.it, Redgifs, and Imgur.
    var includeVideos = true

    /// Save each distinct image only once per run, even if it was posted several times.
    var skipDuplicates = true

    /// Set saved files' creation and modification dates to when the post was made, so they sort
    /// by post date in Finder and Photos.
    var usesPostDates = true

    /// An Imgur API Client ID (free at api.imgur.com). Without one, Imgur albums are read from
    /// their web page, which often only shows the first image.
    var imgurClientID = ""

    /// Limits Reddit profile downloads to posts made between `startDate` and `endDate`.
    var limitsDates = false
    var startDate = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .now
    var endDate = Date.now

    /// Limits Reddit profile downloads to these subreddits; empty means all of them.
    var subreddits: Set<String> = []

    /// Post a notification when everything has finished downloading.
    var notifiesWhenFinished = true

    /// Analyze saved images on device afterwards, for smart search and highlights.
    var analyzesMedia = true

    /// Also add saved images and videos to the Photos library. Only offered on iOS.
    var savesToPhotos = false

    /// What a Reddit user's folder is called. Defaults to just their username.
    var profileFolderStyle = ProfileFolderStyle.username

    /// Write a Markdown report of a Reddit profile's activity into its folder after downloading.
    var savesReport = true

    /// Show the job's folder in Finder once a download finishes. Only offered on macOS.
    var revealsWhenFinished = false

    /// When several users or files are added, download each one and move straight on to the next.
    var processesQueueAutomatically = true

    /// Write a SHA-256 fingerprint of every saved file, so it can later be shown to be unchanged.
    var writesHashes = true

    init() {}
}

nonisolated extension DownloadOptions {
    private enum CodingKeys: String, CodingKey {
        case scope, scanScripts, minimumImageBytes, concurrentPosts, includeHiddenPosts, includeVideos
        case skipDuplicates, usesPostDates, imgurClientID, limitsDates, startDate, endDate, subreddits
        case notifiesWhenFinished, analyzesMedia, savesToPhotos, profileFolderStyle, savesReport, revealsWhenFinished
        case processesQueueAutomatically, redditPagesAtOnce, writesHashes
    }

    /// Reads each option on its own, keeping the default for any that are missing, so options saved
    /// by an earlier version still load after new ones are added.
    init(from decoder: any Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)

        func read<Value: Decodable>(_ key: CodingKeys, into value: inout Value) {
            if let decoded = try? container.decodeIfPresent(Value.self, forKey: key) {
                value = decoded
            }
        }

        read(.scope, into: &scope)
        read(.scanScripts, into: &scanScripts)
        read(.minimumImageBytes, into: &minimumImageBytes)
        read(.concurrentPosts, into: &concurrentPosts)
        read(.includeHiddenPosts, into: &includeHiddenPosts)
        read(.includeVideos, into: &includeVideos)
        read(.skipDuplicates, into: &skipDuplicates)
        read(.usesPostDates, into: &usesPostDates)
        read(.imgurClientID, into: &imgurClientID)
        read(.limitsDates, into: &limitsDates)
        read(.startDate, into: &startDate)
        read(.endDate, into: &endDate)
        read(.subreddits, into: &subreddits)
        read(.notifiesWhenFinished, into: &notifiesWhenFinished)
        read(.analyzesMedia, into: &analyzesMedia)
        read(.savesToPhotos, into: &savesToPhotos)
        read(.profileFolderStyle, into: &profileFolderStyle)
        read(.savesReport, into: &savesReport)
        read(.revealsWhenFinished, into: &revealsWhenFinished)
        read(.processesQueueAutomatically, into: &processesQueueAutomatically)
        read(.redditPagesAtOnce, into: &redditPagesAtOnce)
        read(.writesHashes, into: &writesHashes)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(scope, forKey: .scope)
        try container.encode(scanScripts, forKey: .scanScripts)
        try container.encode(minimumImageBytes, forKey: .minimumImageBytes)
        try container.encode(concurrentPosts, forKey: .concurrentPosts)
        try container.encode(includeHiddenPosts, forKey: .includeHiddenPosts)
        try container.encode(includeVideos, forKey: .includeVideos)
        try container.encode(skipDuplicates, forKey: .skipDuplicates)
        try container.encode(usesPostDates, forKey: .usesPostDates)
        try container.encode(imgurClientID, forKey: .imgurClientID)
        try container.encode(limitsDates, forKey: .limitsDates)
        try container.encode(startDate, forKey: .startDate)
        try container.encode(endDate, forKey: .endDate)
        try container.encode(subreddits, forKey: .subreddits)
        try container.encode(notifiesWhenFinished, forKey: .notifiesWhenFinished)
        try container.encode(analyzesMedia, forKey: .analyzesMedia)
        try container.encode(savesToPhotos, forKey: .savesToPhotos)
        try container.encode(profileFolderStyle, forKey: .profileFolderStyle)
        try container.encode(savesReport, forKey: .savesReport)
        try container.encode(revealsWhenFinished, forKey: .revealsWhenFinished)
        try container.encode(processesQueueAutomatically, forKey: .processesQueueAutomatically)
        try container.encode(redditPagesAtOnce, forKey: .redditPagesAtOnce)
        try container.encode(writesHashes, forKey: .writesHashes)
    }
}
