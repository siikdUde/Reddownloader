import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The main window: a sidebar of jobs beside the open job, or the welcome screen when nothing is open.
/// On iPhone the sidebar collapses behind the job, which shows first.
struct ContentView: View {
    @Environment(DownloadSession.self) private var session
    @State private var isImportingCSV = false
    @State private var isAddingRedditUsers = false
    @State private var isShowingSettings = false
    @State private var isShowingPalette = false
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var compactColumn = NavigationSplitViewColumn.detail

    var body: some View {
        @Bindable var session = session

        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            SidebarView(showJob: showJob)
                .navigationSplitViewColumnWidth(min: 230, ideal: Theme.sidebarWidth, max: 340)
        } detail: {
            DetailView()
                #if os(iOS)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ContentToolbar(importCSV: importCSV, addRedditUsers: addRedditUsers, showSettings: showSettings, showCommandPalette: showCommandPalette)
                }
                #endif
        }
        #if os(macOS)
        .frame(minWidth: 820, minHeight: 520)
        .navigationTitle(title)
        .toolbar {
            ContentToolbar(importCSV: importCSV, addRedditUsers: addRedditUsers, showSettings: showSettings, showCommandPalette: showCommandPalette)
        }
        #endif
        .sheet(isPresented: $isShowingPalette) {
            CommandPalette(commands: paletteCommands)
        }
        .fileImporter(
            isPresented: $isImportingCSV,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText],
            allowsMultipleSelection: true,
            onCompletion: openCSVs
        )
        .sheet(isPresented: $isAddingRedditUsers) {
            RedditUserSheet()
        }
        #if os(iOS)
        .sheet(isPresented: $isShowingSettings) {
            SettingsSheet()
        }
        #endif
        .quickLookPreview($session.previewedFile, in: session.previewFiles)
        .dropDestination(for: URL.self) { urls, _ in
            session.openCSVs(urls)
            return !urls.isEmpty
        }
        .sensoryFeedback(trigger: session.finishedJobs.first?.id) { _, _ in
            guard let job = session.finishedJobs.first else { return nil }
            return job.failedCount > 0 ? .warning : .success
        }
        .alert("Something Went Wrong", isPresented: $session.isShowingError) {
        } message: {
            Text(session.errorMessage ?? "")
        }
        .environment(\.appActions, AppActions(addRedditUsers: addRedditUsers, importCSV: importCSV, showCommandPalette: showCommandPalette))
        .onChange(of: session.destination) {
            // Choosing a tool or the library in the sidebar shows it on iPhone too.
            compactColumn = .detail
        }
        .onChange(of: session.hasJob) {
            // A job opened from Shortcuts or the sidebar should be visible on iPhone.
            if session.hasJob {
                compactColumn = .detail
            }
        }
    }

    private var title: String {
        session.hasJob ? session.jobTitle : String(localized: "Post Image Downloader")
    }

    private func importCSV() {
        isImportingCSV = true
    }

    private func addRedditUsers() {
        isAddingRedditUsers = true
    }

    private func showSettings() {
        isShowingSettings = true
    }

    private func showCommandPalette() {
        isShowingPalette = true
    }

    /// Everything the command palette offers, with commands that can't run right now disabled.
    private var paletteCommands: [PaletteCommand] {
        var commands = [
            PaletteCommand(id: "home", title: String(localized: "Go to Start"), subtitle: session.hasJob ? session.jobTitle : "", systemImage: "house", group: .view) {
                session.destination = .home
            },
            PaletteCommand(id: "library", title: String(localized: "All Tools"), subtitle: String(localized: "Browse every tool by category"), systemImage: "square.grid.2x2", group: .view) {
                session.destination = .library
            },
            PaletteCommand(id: "add-users", title: String(localized: "Add Reddit Users…"), subtitle: String(localized: "Look up one or more users"), systemImage: "person.crop.circle.badge.plus", group: .jobs, action: addRedditUsers),
            PaletteCommand(id: "open-csv", title: String(localized: "Open CSV Files…"), systemImage: "doc.badge.plus", group: .jobs, action: importCSV),
            PaletteCommand(id: "reveal", title: String(localized: FileRevealer.actionTitle), subtitle: session.jobTitle, systemImage: "folder", group: .jobs, isEnabled: session.jobFolder != nil, action: session.revealJobFolder),
            PaletteCommand(id: "report", title: String(localized: "Save Profile Report"), subtitle: String(localized: "Markdown report in the user’s folder"), systemImage: "doc.text.magnifyingglass", group: .jobs, isEnabled: session.profile != nil) {
                session.saveProfileReport()
            },
            PaletteCommand(id: "start-queue", title: String(localized: "Start Up Next"), subtitle: String(localized: "\(session.queue.count) waiting"), systemImage: "play.fill", group: .download, isEnabled: !session.queue.isEmpty && !session.isRunning, action: session.startQueue),
            PaletteCommand(id: "download", title: String(localized: "Download"), subtitle: session.jobTitle, systemImage: "arrow.down.circle", group: .download, isEnabled: session.canStart && session.outputFolder != nil, action: session.start),
            PaletteCommand(id: "stop", title: String(localized: "Stop"), systemImage: "stop.fill", group: .download, isEnabled: session.isRunning || session.isLoading, action: session.cancel),
            PaletteCommand(id: "retry", title: String(localized: "Retry Failed"), systemImage: "arrow.clockwise", group: .download, isEnabled: session.canRetry, action: session.retryFailed)
        ]
        for panel in ToolPanel.allCases {
            commands.append(PaletteCommand(
                id: "panel-\(panel.rawValue)",
                title: String(localized: panel.title),
                subtitle: String(localized: panel.subtitle),
                systemImage: panel.systemImage,
                group: .panels,
                // Locked tools still open, to explain what they need.
                isEnabled: true
            ) {
                session.activePanel = panel
            })
        }
        #if os(macOS)
        commands.append(PaletteCommand(id: "settings", title: String(localized: "Settings"), systemImage: "gearshape", group: .view) {
            openSettings()
        })
        #else
        commands.append(PaletteCommand(id: "settings", title: String(localized: "Settings"), systemImage: "gearshape", group: .view, action: showSettings))
        #endif
        return commands
    }

    private func showJob() {
        compactColumn = .detail
    }

    private func openCSVs(_ result: Result<[URL], any Error>) {
        // Several files are downloaded one after another.
        if case .success(let urls) = result {
            session.openCSVs(urls)
        }
    }
}

#Preview {
    ContentView()
        .environment(DownloadSession())
}
