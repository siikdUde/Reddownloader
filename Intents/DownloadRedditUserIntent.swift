import AppIntents

/// Opens one or more Reddit users from Shortcuts, Siri, or Spotlight, and can start downloading
/// straight away.
struct DownloadRedditUserIntent: AppIntent {
    static let title: LocalizedStringResource = "Download Reddit User"
    static let description = IntentDescription(
        "Finds a Reddit user’s media posts, including deleted and hidden ones, and opens them in Reddownloader.",
        categoryName: "Reddit"
    )

    /// The app shows the user's posts, so it comes to the foreground.
    static let supportedModes: IntentModes = .foreground

    @Parameter(
        title: "Usernames",
        description: "One or more usernames, u/ names, or profile links, separated by spaces or commas."
    )
    var usernames: String

    @Parameter(title: "Start Downloading", default: true)
    var startsDownloading: Bool

    @Dependency private var session: DownloadSession

    static var parameterSummary: some ParameterSummary {
        Summary("Download \(\.$usernames)") {
            \.$startsDownloading
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        session.openProfiles(usernames, startsWhenReady: startsDownloading)
        return .result()
    }
}
