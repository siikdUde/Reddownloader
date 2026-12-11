import AppIntents

/// Downloads new posts from every followed Reddit user, e.g. from a daily Shortcuts automation.
struct CheckFollowedUsersIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Followed Reddit Users"
    static let description = IntentDescription(
        "Downloads new posts from everyone you follow in Reddownloader. Posts already saved are skipped.",
        categoryName: "Reddit"
    )

    static let supportedModes: IntentModes = .foreground

    @Dependency private var session: DownloadSession

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let count = session.following.users.count
        guard count > 0 else {
            return .result(dialog: "You aren’t following anyone yet. Open a Reddit user and choose Follow.")
        }
        session.checkFollowedUsers()
        return .result(dialog: "Checking \(count) followed users for new posts.")
    }
}
