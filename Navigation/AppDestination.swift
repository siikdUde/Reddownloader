import Foundation

/// What the main window's detail column shows. The sidebar, the Tools menu, the command palette,
/// and links inside tools all navigate by setting this one value.
enum AppDestination: Hashable {
    /// The open job, the loading screen, or the welcome screen when nothing is open.
    case home
    /// Every tool, grouped and searchable.
    case library
    case tool(ToolPanel)
}
