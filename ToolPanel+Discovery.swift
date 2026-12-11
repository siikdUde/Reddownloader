import SwiftUI

/// What helps people find tools: category styling, plain explanations of what each tool needs,
/// search matching, and suggestions that fit what's open.
extension ToolPanel.Category {
    var systemImage: String {
        switch self {
        case .profile: "person.text.rectangle"
        case .media: "photo.on.rectangle.angled"
        case .forensics: "magnifyingglass.circle"
        case .osint: "binoculars"
        case .organize: "tray.full"
        case .monitor: "bell.badge"
        }
    }

    var tint: Color {
        switch self {
        case .profile: .orange
        case .media: .pink
        case .forensics: .purple
        case .osint: .blue
        case .organize: .green
        case .monitor: .teal
        }
    }

    var summary: LocalizedStringResource {
        switch self {
        case .profile: "Understand one account: rhythm, communities, language, and forecasts."
        case .media: "View, convert, edit, and transcribe what was downloaded."
        case .forensics: "Where images came from, whether they were edited, and what’s still online."
        case .osint: "Research across accounts, communities, archives, and the web."
        case .organize: "Tag, rename, package, and export your findings."
        case .monitor: "Keep watch over accounts and group them into cases."
        }
    }

    var tools: [ToolPanel] {
        ToolPanel.allCases.filter { $0.category == self }
    }
}

extension ToolPanel.Requirement {
    /// What a tool needs, in words, for when it can't open yet.
    var explanation: LocalizedStringResource {
        switch self {
        case .profile: "Open a Reddit user to use this tool."
        case .files: "Open a Reddit user or a CSV file, and choose where downloads are saved."
        case .none: "Choose where downloads are saved to use this tool."
        }
    }

    var shortLabel: LocalizedStringResource {
        switch self {
        case .profile: "Needs a Reddit user"
        case .files: "Needs downloads"
        case .none: "Works anytime"
        }
    }
}

extension ToolPanel {
    /// Whether the tool matches search text, by its name, description, or category.
    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        return [String(localized: title), String(localized: subtitle), String(localized: category.title)]
            .contains { $0.localizedStandardContains(trimmed) }
    }

    /// Good next steps for what's open: an account's essentials, a download's media tools, or
    /// cross-account research when nothing is open.
    @MainActor
    static func suggestions(for session: DownloadSession) -> [ToolPanel] {
        if session.profile != nil {
            return [.investigationReport, .commentExplorer, .masterTimeline, .forecast, .gallery, .metadata]
        }
        if session.hasJob {
            return [.gallery, .metadata, .textFinder, .reverseSearch, .linkHealth, .export]
        }
        return [.accountLookup, .archiveSearch, .trends, .usernameSweep, .communityRecon, .cases]
    }
}
