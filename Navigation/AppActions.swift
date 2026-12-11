import SwiftUI

/// Window-level actions that live in `ContentView`, such as presenting the add-users sheet,
/// made available to any view that needs to offer them, like a tool that needs a Reddit user.
struct AppActions {
    var addRedditUsers: () -> Void = {}
    var importCSV: () -> Void = {}
    var showCommandPalette: () -> Void = {}
}

extension EnvironmentValues {
    @Entry var appActions = AppActions()
}
