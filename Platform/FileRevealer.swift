import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shows saved files in the platform's file browser: selected in Finder on macOS, or the
/// containing folder in the Files app on iOS.
enum FileRevealer {
    /// The name of the file browser, for button titles such as "Show in Finder".
    static var actionTitle: LocalizedStringResource {
        #if os(macOS)
        "Show in Finder"
        #else
        "Show in Files"
        #endif
    }

    /// The same, for a single post's files.
    static var linkActionTitle: LocalizedStringResource {
        #if os(macOS)
        "Show Files in Finder"
        #else
        "Show Files in Files App"
        #endif
    }

    static func reveal(_ urls: [URL]) {
        guard let first = urls.first else { return }
        #if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        #else
        // The Files app can't select files, so open the folder that holds them.
        // `shareddocuments://` opens a local path in Files; it works for the app's own
        // Documents folder, which the app shares through `UIFileSharingEnabled`.
        let folder = first.hasDirectoryPath ? first : first.deletingLastPathComponent()
        var components = URLComponents(url: folder, resolvingAgainstBaseURL: false)
        components?.scheme = "shareddocuments"
        if let url = components?.url {
            UIApplication.shared.open(url)
        }
        #endif
    }
}
