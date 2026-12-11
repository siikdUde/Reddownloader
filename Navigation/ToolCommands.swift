import SwiftUI

/// A Tools menu in the menu bar listing every tool by category, plus shortcuts for moving
/// between the open job and the tool library.
struct ToolCommands: Commands {
    let session: DownloadSession

    var body: some Commands {
        CommandMenu("Tools") {
            Button("Go to Start") {
                session.destination = .home
            }
            .keyboardShortcut("0", modifiers: .command)

            Button("All Tools") {
                session.destination = .library
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            if !session.recentTools.isEmpty {
                Section("Recent") {
                    // ⌘1 to ⌘4 reopen the most recent tools.
                    ForEach(Array(session.recentTools.prefix(4).enumerated()), id: \.element) { index, panel in
                        Button(String(localized: panel.title)) {
                            session.destination = .tool(panel)
                        }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                    }
                }
            }

            Divider()

            ForEach(ToolPanel.Category.allCases) { category in
                Menu(String(localized: category.title)) {
                    ForEach(category.tools) { panel in
                        Button {
                            session.destination = .tool(panel)
                        } label: {
                            Label(String(localized: panel.title), systemImage: panel.systemImage)
                        }
                    }
                }
            }
        }
    }
}
