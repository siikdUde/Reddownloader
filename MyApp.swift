import AppIntents
import SwiftUI

@main struct MyApp: App {
    /// Shared by the main window, the Settings window, and App Intents.
    @State private var session: DownloadSession

    init() {
        let session = DownloadSession()
        _session = State(initialValue: session)
        AppDependencyManager.shared.add(dependency: session)
        // Resumes keyword watching if it was on when the app last quit.
        _ = KeywordMonitor.shared
    }

    var body: some Scene {
        #if os(macOS)
        Window("Post Image Downloader", id: "main") {
            ContentView()
                .environment(session)
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            SidebarCommands()
            ToolCommands(session: session)
        }

        Settings {
            SettingsView()
                .environment(session)
        }
        #else
        WindowGroup {
            ContentView()
                .environment(session)
        }
        #endif
    }
}
