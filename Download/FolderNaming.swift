import Foundation

/// Builds the flat layout: every image goes straight into `<output>/<csv name>/`,
/// named `row-00012_01_<image name>.jpg` so files sort in CSV order. Reddit profiles go into
/// `<output>/<username>/` (or `u_<username>`, see ``ProfileFolderStyle``) with files named `2026-12-05_1abcde_01_<image name>.jpg`.
nonisolated enum FolderNaming {
    /// The part of the file name shared by all images from one link, e.g. `row-00012` or `row-00012-2`.
    static func filePrefix(for link: PostLink) -> String {
        // Dates and post IDs stay the same when the profile gains posts, so re-runs skip saved files.
        if let post = link.redditPost {
            let date = post.created?.formatted(.iso8601.year().month().day())
            // Comment IDs are a separate sequence from post IDs, so they're marked to keep names unique.
            let id = post.kind == .comment ? "c-\(post.postID)" : post.postID
            return [date, id].compactMap(\.self).joined(separator: "_")
        }

        var name = "row-\(zeroPadded(link.rowNumber, width: 5))"
        if link.indexInRow > 1 {
            name += "-\(link.indexInRow)"
        }
        return name
    }

    static func profileFolderName(for username: String, style: ProfileFolderStyle = .username) -> String {
        style.folderName(for: username)
    }

    /// Replaces anything that isn't safe in a file name with dashes.
    static func sanitize(_ text: String, maxLength: Int = 60) -> String {
        var result = ""
        var lastWasDash = false

        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "." {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash, !result.isEmpty {
                result.append("-")
                lastWasDash = true
            }
        }

        let trimSet = CharacterSet(charactersIn: "-.")
        result = String(result.prefix(maxLength)).trimmingCharacters(in: trimSet)
        return result.isEmpty ? "untitled" : result
    }

    static func zeroPadded(_ number: Int, width: Int) -> String {
        let digits = String(number)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
