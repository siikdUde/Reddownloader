import SwiftUI

/// The open job's Tools button: clicking opens the tool library; holding (or the arrow) shows
/// suggestions for this job and every category as a submenu. Locked tools still open, to
/// explain what they need, so nothing is mysteriously grayed out.
struct ToolsMenu: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        Menu {
            Section("Suggested") {
                ForEach(ToolPanel.suggestions(for: session)) { panel in
                    button(for: panel)
                }
            }
            ForEach(ToolPanel.Category.allCases) { category in
                Menu {
                    ForEach(category.tools) { panel in
                        button(for: panel)
                    }
                } label: {
                    Label(String(localized: category.title), systemImage: category.systemImage)
                }
            }
            Divider()
            Button("All Tools…", systemImage: "square.grid.2x2") {
                session.destination = .library
            }
        } label: {
            Label("Tools", systemImage: "square.grid.2x2")
        } primaryAction: {
            session.destination = .library
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .help("Open the tool library; hold for suggestions")
    }

    private func button(for panel: ToolPanel) -> some View {
        Button {
            session.destination = .tool(panel)
        } label: {
            Label {
                Text(panel.title)
                Text(session.canOpen(panel) ? panel.subtitle : panel.requirement.shortLabel)
            } icon: {
                Image(systemName: panel.systemImage)
            }
        }
    }
}
