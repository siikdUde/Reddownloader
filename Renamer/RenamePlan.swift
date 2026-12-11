import Foundation

/// How renamed files are written.
nonisolated enum RenameMode: String, CaseIterable, Identifiable, Sendable {
    case hardLink
    case copy

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .hardLink: "Link (no extra space)"
        case .copy: "Copy"
        }
    }
}

/// A file-naming template such as `{date} {sub} - {title}`. A `/` makes subfolders.
nonisolated struct RenameTemplate: Hashable, Sendable {
    var pattern: String

    struct Token: Identifiable, Sendable {
        let name: String
        let meaning: LocalizedStringResource
        var id: String { name }
    }

    static let tokens: [Token] = [
        Token(name: "{date}", meaning: "Post date, 2024-05-17"),
        Token(name: "{time}", meaning: "Post time, 1403"),
        Token(name: "{year}", meaning: "Year"),
        Token(name: "{month}", meaning: "Month, 05"),
        Token(name: "{day}", meaning: "Day, 17"),
        Token(name: "{sub}", meaning: "Subreddit or site"),
        Token(name: "{title}", meaning: "Post title"),
        Token(name: "{id}", meaning: "Post ID"),
        Token(name: "{user}", meaning: "Username or CSV name"),
        Token(name: "{n}", meaning: "Number within the post, 1, 2…"),
        Token(name: "{index}", meaning: "Running number, 0001…"),
        Token(name: "{original}", meaning: "Current file name"),
        Token(name: "{kind}", meaning: "post or comment")
    ]

    static let presets: [(name: LocalizedStringResource, pattern: String)] = [
        ("Date, community, title", "{date} {sub} - {title} ({n})"),
        ("Archive style", "{user}_{date}_{id}_{n}"),
        ("Folders by community", "{sub}/{date} {title} ({n})"),
        ("Folders by year and month", "{year}/{month}/{date} {sub} {title} ({n})"),
        ("Numbered", "{user} {index}")
    ]

    /// The relative path for one file, without its extension.
    func path(for item: ExportItem, file: URL, numberInPost: Int, index: Int, user: String, total: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = item.created.map { calendar.dateComponents(in: .current, from: $0) }
        func padded(_ value: Int?, _ width: Int) -> String {
            guard let value else { return "" }
            return String(repeating: "0", count: max(width - String(value).count, 0)) + String(value)
        }
        let date = parts.map { "\(padded($0.year, 4))-\(padded($0.month, 2))-\(padded($0.day, 2))" } ?? "undated"
        let values: [String: String] = [
            "{date}": date,
            "{time}": parts.map { padded($0.hour, 2) + padded($0.minute, 2) } ?? "",
            "{year}": parts.map { padded($0.year, 4) } ?? "undated",
            "{month}": parts.map { padded($0.month, 2) } ?? "",
            "{day}": parts.map { padded($0.day, 2) } ?? "",
            "{sub}": item.subreddit,
            "{title}": String(item.title.prefix(80)),
            "{id}": item.postID,
            "{user}": user,
            "{n}": String(numberInPost),
            "{index}": padded(index, max(String(total).count, 4)),
            "{original}": file.deletingPathExtension().lastPathComponent,
            "{kind}": item.isComment ? "comment" : "post"
        ]
        var result = pattern
        for (token, value) in values {
            result = result.replacing(token, with: Self.cleaned(value))
        }
        let components = result.split(separator: "/").map { component in
            component.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        }
        .filter { !$0.isEmpty }
        return components.isEmpty ? file.deletingPathExtension().lastPathComponent : components.joined(separator: "/")
    }

    /// Removes characters file systems reject, and collapses runs of spaces.
    private static func cleaned(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        let replaced = value.unicodeScalars.map { forbidden.contains($0) ? " " : String($0) }.joined()
        return replaced.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}

/// One file's old and new names.
nonisolated struct RenameStep: Identifiable, Sendable {
    let source: URL
    /// Relative to the output folder, with extension.
    let destination: String
    var id: URL { source }
}

nonisolated enum RenamePlanner {
    /// Works out every file's new name, numbering duplicates so nothing is overwritten.
    static func plan(_ items: [ExportItem], template: RenameTemplate, user: String) -> [RenameStep] {
        let total = items.reduce(0) { $0 + $1.files.count }
        var used = Set<String>()
        var steps: [RenameStep] = []
        var index = 0
        // Oldest first, so running numbers follow the timeline.
        let ordered = items.sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }
        for item in ordered {
            for (offset, file) in item.files.enumerated() {
                index += 1
                let base = template.path(for: item, file: file, numberInPost: offset + 1, index: index, user: user, total: total)
                let ext = file.pathExtension.isEmpty ? "" : "." + file.pathExtension.lowercased()
                var candidate = base + ext
                var counter = 2
                while used.contains(candidate.lowercased()) {
                    candidate = "\(base) (\(counter))\(ext)"
                    counter += 1
                }
                used.insert(candidate.lowercased())
                steps.append(RenameStep(source: file, destination: candidate))
            }
        }
        return steps
    }

    struct Result: Sendable {
        let folder: URL
        var written = 0
        var failed: [String] = []
    }

    @concurrent
    static func apply(_ steps: [RenameStep], mode: RenameMode, into folder: URL, progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> Result {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var result = Result(folder: folder)
        var map = ["original,renamed"]
        for (offset, step) in steps.enumerated() {
            try Task.checkCancellation()
            let destination = folder.appending(path: step.destination)
            do {
                try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if manager.fileExists(atPath: destination.path(percentEncoded: false)) {
                    try manager.removeItem(at: destination)
                }
                switch mode {
                case .hardLink:
                    // Falls back to a copy across volumes, where links aren't possible.
                    do {
                        try manager.linkItem(at: step.source, to: destination)
                    } catch {
                        try manager.copyItem(at: step.source, to: destination)
                    }
                case .copy:
                    try manager.copyItem(at: step.source, to: destination)
                }
                result.written += 1
                map.append("\"\(step.source.lastPathComponent.replacing("\"", with: "\"\""))\",\"\(step.destination.replacing("\"", with: "\"\""))\"")
            } catch {
                result.failed.append(step.source.lastPathComponent)
            }
            if offset % 10 == 0 || offset == steps.count - 1 {
                await progress(offset + 1, steps.count)
            }
        }
        try (map.joined(separator: "\n") + "\n").write(to: folder.appending(path: "rename-map.csv"), atomically: true, encoding: .utf8)
        return result
    }
}
