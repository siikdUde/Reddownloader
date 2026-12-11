import Foundation

/// Writes `manifest.csv` into the job folder, mapping every link to its file prefix and result.
/// Reddit profile jobs also record each post's date, subreddit, title, and visibility, so the
/// saved files keep their context.
nonisolated enum ManifestWriter {
    static func write(links: [PostLink], statuses: [PostLink.ID: LinkStatus], to folder: URL) throws {
        let isProfile = links.contains { $0.redditPost != nil }
        var lines = [
            isProfile
                ? "row,kind,post_id,posted_utc,subreddit,title,post_url,file_prefix,status,files,recovered,visibility"
                : "row,post_url,file_prefix,status,images"
        ]

        for link in links {
            let status = statuses[link.id] ?? .pending
            var fields = [String(link.rowNumber)]

            if let post = link.redditPost {
                fields += [
                    post.kind.rawValue,
                    post.postID,
                    post.created?.formatted(.iso8601) ?? "",
                    post.subreddit,
                    post.title
                ]
            }

            fields += [
                link.url.absoluteString,
                FolderNaming.filePrefix(for: link),
                description(of: status),
                String(fileCount(for: status))
            ]

            if let post = link.redditPost {
                fields += [String(recoveredCount(for: status)), post.visibility.rawValue]
            }
            lines.append(fields.map(escape).joined(separator: ","))
        }

        let text = lines.joined(separator: "\n") + "\n"
        try text.write(to: folder.appending(path: "manifest.csv"), atomically: true, encoding: .utf8)
    }

    private static func description(of status: LinkStatus) -> String {
        switch status {
        case .pending: "not started"
        case .working: "in progress"
        case .finished: "downloaded"
        case .noImages: "no images found"
        case .failed(let message): "failed: \(message)"
        case .cancelled: "cancelled"
        case .excluded: "not included"
        }
    }

    private static func fileCount(for status: LinkStatus) -> Int {
        if case .finished(let saved, let existing, _, _, _) = status {
            saved + existing
        } else {
            0
        }
    }

    private static func recoveredCount(for status: LinkStatus) -> Int {
        if case .finished(_, _, _, _, let recovered) = status {
            recovered
        } else {
            0
        }
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else {
            return field
        }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }
}
