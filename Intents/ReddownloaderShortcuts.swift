import AppIntents

/// Shortcuts that appear in the Shortcuts app and Spotlight, and can be run by asking Siri.
struct ReddownloaderShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DownloadRedditUserIntent(),
            phrases: [
                "Download a Reddit user with \(.applicationName)",
                "Save Reddit posts with \(.applicationName)"
            ],
            shortTitle: "Download Reddit User",
            systemImageName: "person.crop.circle.badge.plus"
        )
        AppShortcut(
            intent: CheckFollowedUsersIntent(),
            phrases: [
                "Check for new posts in \(.applicationName)",
                "Update my followed users in \(.applicationName)"
            ],
            shortTitle: "Check Followed Users",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
