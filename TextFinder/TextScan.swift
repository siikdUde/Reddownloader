import Foundation
import UniformTypeIdentifiers
import Vision

/// Text read from one image.
nonisolated struct ImageText: Identifiable, Codable, Hashable, Sendable {
    let file: URL
    let lines: [String]
    var postTitle: String?

    var id: URL { file }
    var fullText: String { lines.joined(separator: "\n") }
}

/// A contact detail or handle found inside image text.
nonisolated struct FoundDetail: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case link
        case email
        case phone
        case redditUser
        case subreddit
        case handle

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .link: "Links"
            case .email: "Email Addresses"
            case .phone: "Phone Numbers"
            case .redditUser: "Reddit Users"
            case .subreddit: "Subreddits"
            case .handle: "Social Handles"
            }
        }

        var systemImage: String {
            switch self {
            case .link: "link"
            case .email: "envelope"
            case .phone: "phone"
            case .redditUser: "person.crop.circle"
            case .subreddit: "r.circle"
            case .handle: "at"
            }
        }
    }

    let kind: Kind
    let value: String
    var files: [URL]

    var id: String { "\(kind.rawValue):\(value.lowercased())" }

    /// Where the detail can be opened, if anywhere.
    var url: URL? {
        switch kind {
        case .link: URL(string: value.contains("://") ? value : "https://\(value)")
        case .email: URL(string: "mailto:\(value)")
        case .phone: URL(string: "tel:\(value.filter { $0.isNumber || $0 == "+" })")
        case .redditUser: URL(string: "https://www.reddit.com/\(value)")
        case .subreddit: URL(string: "https://www.reddit.com/\(value)")
        case .handle: nil
        }
    }
}

/// Reads text out of every saved image with Vision, caching results beside the files so a second
/// visit is instant.
nonisolated enum TextScan {
    static let cacheName = ".reddownloader-text.json"

    private struct CacheEntry: Codable {
        let modified: Date
        let lines: [String]
    }

    @concurrent
    static func scan(_ items: [ExportItem], in folder: URL, progress: @escaping @Sendable (Int, Int) async -> Void) async -> [ImageText] {
        let cacheURL = folder.appending(path: cacheName)
        var cache = (try? JSONDecoder().decode([String: CacheEntry].self, from: Data(contentsOf: cacheURL))) ?? [:]

        let entries = items.flatMap { item in
            item.files.filter(isStillImage).map { (file: $0, title: item.title) }
        }
        var results: [ImageText] = []
        for (offset, entry) in entries.enumerated() {
            if Task.isCancelled { break }
            let name = entry.file.lastPathComponent
            let modified = (try? entry.file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let lines: [String]
            if let cached = cache[name], cached.modified == modified {
                lines = cached.lines
            } else {
                lines = await recognize(entry.file)
                cache[name] = CacheEntry(modified: modified, lines: lines)
            }
            if !lines.isEmpty {
                results.append(ImageText(file: entry.file, lines: lines, postTitle: entry.title))
            }
            await progress(offset + 1, entries.count)
        }
        try? JSONEncoder().encode(cache).write(to: cacheURL, options: .atomic)
        return results
    }

    private static func recognize(_ file: URL) async -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        guard let observations = try? await request.perform(on: file) else { return [] }
        return observations.compactMap { $0.topCandidates(1).first?.string }
    }

    private static func isStillImage(_ file: URL) -> Bool {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    // MARK: - Details

    // Swift regexes can't look behind, so each pattern consumes the character before the match
    // and captures the part that matters.
    private static let redditUser = /(?:^|[^A-Za-z0-9_])\/?(u\/[A-Za-z0-9_-]{3,20})/
    private static let subreddit = /(?:^|[^A-Za-z0-9_])\/?(r\/[A-Za-z0-9_]{2,21})/
    private static let handle = /(?:^|[^A-Za-z0-9_.@])(@[A-Za-z0-9_][A-Za-z0-9_.]{1,29})/

    /// Links, email addresses, phone numbers, and usernames in the text, each with the images it
    /// appears in, most widespread first.
    static func details(in texts: [ImageText]) -> [FoundDetail] {
        var found: [String: FoundDetail] = [:]
        func add(_ kind: FoundDetail.Kind, _ value: String, _ file: URL) {
            let detail = FoundDetail(kind: kind, value: value, files: [file])
            if found[detail.id] == nil {
                found[detail.id] = detail
            } else if found[detail.id]?.files.contains(file) == false {
                found[detail.id]?.files.append(file)
            }
        }

        let types: NSTextCheckingResult.CheckingType = [.link, .phoneNumber]
        let detector = try? NSDataDetector(types: types.rawValue)
        for text in texts {
            let string = text.lines.joined(separator: " ")
            let range = NSRange(string.startIndex..., in: string)
            for match in detector?.matches(in: string, range: range) ?? [] {
                if let url = match.url {
                    if url.scheme == "mailto" {
                        add(.email, url.absoluteString.replacing("mailto:", with: ""), text.file)
                    } else if let matched = Range(match.range, in: string) {
                        add(.link, String(string[matched]), text.file)
                    }
                } else if let phone = match.phoneNumber, phone.filter(\.isNumber).count >= 7 {
                    add(.phone, phone, text.file)
                }
            }
            for match in string.matches(of: redditUser) {
                add(.redditUser, String(match.output.1), text.file)
            }
            for match in string.matches(of: subreddit) {
                add(.subreddit, String(match.output.1), text.file)
            }
            for match in string.matches(of: handle) {
                add(.handle, String(match.output.1), text.file)
            }
        }
        return found.values.sorted { ($0.files.count, $1.value) > ($1.files.count, $0.value) }
    }

    static func textReport(_ texts: [ImageText]) -> String {
        texts.map { text in
            "=== \(text.file.lastPathComponent)\(text.postTitle.map { " — \($0)" } ?? "")\n\(text.fullText)"
        }
        .joined(separator: "\n\n") + "\n"
    }

    static func detailsCSV(_ details: [FoundDetail]) -> String {
        var lines = ["kind,value,images,files"]
        for detail in details {
            let fields = [detail.kind.rawValue, detail.value, String(detail.files.count), detail.files.map(\.lastPathComponent).joined(separator: " ")]
            lines.append(fields.map { field in
                field.contains(where: { $0 == "," || $0 == "\"" }) ? "\"" + field.replacing("\"", with: "\"\"") + "\"" : field
            }.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
