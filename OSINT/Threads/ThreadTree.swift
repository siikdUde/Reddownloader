import Foundation

/// A post's comments arranged as a conversation.
nonisolated struct ThreadTree: Sendable {
    /// A comment with its depth in the conversation, in reading order.
    struct Row: Identifiable, Sendable {
        let comment: ArchivedComment
        let depth: Int
        let replyCount: Int
        var id: String { comment.id }
    }

    struct Interaction: Identifiable, Sendable {
        let author: String
        let repliedTo: Int
        let repliedBy: Int
        var id: String { author }
        var total: Int { repliedTo + repliedBy }
    }

    let postID: String
    let comments: [ArchivedComment]
    let rows: [Row]
    let authors: Int

    init(postID: String, comments: [ArchivedComment]) {
        self.postID = postID
        self.comments = comments
        let ids = Set(comments.map(\.id))
        var children: [String: [ArchivedComment]] = [:]
        var roots: [ArchivedComment] = []
        for comment in comments {
            // A reply whose parent the archive missed is shown at the top level.
            if let parent = comment.parentCommentID, ids.contains(parent) {
                children[parent, default: []].append(comment)
            } else {
                roots.append(comment)
            }
        }

        func descendants(of id: String) -> Int {
            (children[id] ?? []).reduce(0) { $0 + 1 + descendants(of: $1.id) }
        }

        var rows: [Row] = []
        func walk(_ comment: ArchivedComment, depth: Int) {
            rows.append(Row(comment: comment, depth: depth, replyCount: descendants(of: comment.id)))
            for child in (children[comment.id] ?? []).sorted(by: { $0.created < $1.created }) {
                walk(child, depth: depth + 1)
            }
        }
        for root in roots.sorted(by: { $0.created < $1.created }) {
            walk(root, depth: 0)
        }
        self.rows = rows
        authors = Set(comments.map(\.author)).count
    }

    /// The rows that are `username`'s comments or lead up to them.
    func context(for username: String) -> [Row] {
        let byID = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        var keep = Set<String>()
        for comment in comments where comment.author.caseInsensitiveCompare(username) == .orderedSame {
            var current: ArchivedComment? = comment
            while let node = current, keep.insert(node.id).inserted {
                current = node.parentCommentID.flatMap { byID[$0] }
            }
        }
        return rows.filter { keep.contains($0.id) }
    }

    /// Who `username` replied to in this thread, and who replied to them.
    func interactions(for username: String) -> [Interaction] {
        let byID = Dictionary(uniqueKeysWithValues: comments.map { ($0.id, $0) })
        var to: [String: Int] = [:]
        var from: [String: Int] = [:]
        func isUser(_ name: String) -> Bool { name.caseInsensitiveCompare(username) == .orderedSame }
        for comment in comments {
            guard let parent = comment.parentCommentID.flatMap({ byID[$0] }) else { continue }
            if isUser(comment.author), !isUser(parent.author) {
                to[parent.author, default: 0] += 1
            } else if isUser(parent.author), !isUser(comment.author) {
                from[comment.author, default: 0] += 1
            }
        }
        return Set(to.keys).union(from.keys)
            .filter { $0 != "[deleted]" }
            .map { Interaction(author: $0, repliedTo: to[$0] ?? 0, repliedBy: from[$0] ?? 0) }
            .sorted { ($0.total, $1.author) > ($1.total, $0.author) }
    }

    /// A self-contained web page of the conversation.
    func html(title: String, highlighting username: String?) -> String {
        func escape(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
        }
        let format = Date.ISO8601FormatStyle()
        let items = rows.map { row in
            let mine = username.map { row.comment.author.caseInsensitiveCompare($0) == .orderedSame } ?? false
            return """
            <div class="c\(mine ? " me" : "")" style="margin-left:\(row.depth * 22)px">
            <div class="h"><b>u/\(escape(row.comment.author))</b> · \(format.format(row.comment.created))\(row.comment.score.map { " · \($0) points" } ?? "")</div>
            <div class="b">\(escape(row.comment.body).replacing("\n", with: "<br>"))</div></div>
            """
        }
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>\(escape(title))</title>
        <style>body{font:15px -apple-system,sans-serif;max-width:900px;margin:30px auto;color:#222}
        .c{border-left:2px solid #ddd;padding:6px 10px;margin:6px 0}.me{border-left-color:#ff4500;background:#fff4ee}
        .h{font-size:12px;color:#666;margin-bottom:3px}.b{white-space:normal}</style></head><body>
        <h1>\(escape(title))</h1><p>Post \(escape(postID)) · \(comments.count) archived comments · \(authors) people · saved \(format.format(.now))</p>
        \(items.joined(separator: "\n"))
        </body></html>
        """
    }
}
