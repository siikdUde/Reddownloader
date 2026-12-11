import Foundation

/// Writes a job's posts out as a self-contained HTML gallery, a CSV spreadsheet, and a JSON
/// dataset, next to the downloaded files so the gallery's links keep working offline.
nonisolated enum DatasetExporter {
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case html, csv, json

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .html: "Offline HTML Gallery"
            case .csv: "CSV Spreadsheet"
            case .json: "JSON Dataset"
            }
        }

        var detail: LocalizedStringResource {
            switch self {
            case .html: "A web page that shows every post with its media, searchable, that opens in any browser without internet."
            case .csv: "One row per post for Numbers, Excel, or Google Sheets."
            case .json: "Structured data for scripts and other tools."
            }
        }

        var systemImage: String {
            switch self {
            case .html: "safari"
            case .csv: "tablecells"
            case .json: "curlybraces"
            }
        }

        func fileName(for title: String) -> String {
            let base = FolderNaming.sanitize(title)
            return switch self {
            case .html: "\(base)-gallery.html"
            case .csv: "\(base)-posts.csv"
            case .json: "\(base)-posts.json"
            }
        }
    }

    @concurrent
    static func export(_ items: [ExportItem], formats: Set<Format>, title: String, to folder: URL) async throws -> [URL] {
        var written: [URL] = []
        for format in Format.allCases where formats.contains(format) {
            let file = folder.appending(path: format.fileName(for: title))
            switch format {
            case .html: try html(items, title: title).write(to: file, atomically: true, encoding: .utf8)
            case .csv: try csv(items).write(to: file, atomically: true, encoding: .utf8)
            case .json: try json(items, title: title).write(to: file, options: .atomic)
            }
            written.append(file)
        }
        return written
    }

    // MARK: - CSV

    static func csv(_ items: [ExportItem]) -> String {
        var lines = ["post_id,kind,posted_utc,community,status,title,url,files"]
        for item in items {
            let fields = [
                item.postID,
                item.isComment ? "comment" : "post",
                item.created.map { $0.formatted(.iso8601) } ?? "",
                item.subreddit,
                item.visibility,
                item.title,
                item.url.absoluteString,
                item.files.map(\.lastPathComponent).joined(separator: "; ")
            ]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"" + value.replacing("\"", with: "\"\"") + "\""
    }

    // MARK: - JSON

    static func json(_ items: [ExportItem], title: String) throws -> Data {
        let posts: [[String: Any]] = items.map { item in
            [
                "id": item.postID,
                "kind": item.isComment ? "comment" : "post",
                "posted_utc": item.created.map { $0.formatted(.iso8601) } ?? NSNull(),
                "community": item.subreddit,
                "status": item.visibility,
                "title": item.title,
                "url": item.url.absoluteString,
                "files": item.files.map(\.lastPathComponent)
            ]
        }
        let document: [String: Any] = [
            "source": title,
            "exported_utc": Date.now.formatted(.iso8601),
            "count": items.count,
            "posts": posts
        ]
        return try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
    }

    // MARK: - HTML

    static func html(_ items: [ExportItem], title: String) -> String {
        let cards = items.filter { !$0.files.isEmpty }.map { item -> String in
            let media = item.files.prefix(4).map { file -> String in
                let source = escape(file.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.lastPathComponent)
                return MediaHost.isVideo(file)
                    ? "<video src=\"\(source)\" controls preload=\"metadata\"></video>"
                    : "<a href=\"\(source)\"><img src=\"\(source)\" loading=\"lazy\" alt=\"\"></a>"
            }.joined()
            let more = item.files.count > 4 ? "<span class=\"more\">+\(item.files.count - 4)</span>" : ""
            let date = item.created.map { $0.formatted(.iso8601.year().month().day()) } ?? ""
            let status = item.visibility.isEmpty || item.visibility == "visible" ? "" : "<span class=\"badge \(escape(item.visibility))\">\(escape(item.visibility))</span>"
            return """
            <article data-search="\(escape((item.title + " " + item.subreddit).lowercased()))">
              <div class="media">\(media)\(more)</div>
              <h3><a href="\(escape(item.url.absoluteString))">\(escape(item.title))</a></h3>
              <p>r/\(escape(item.subreddit)) · \(date) \(status)</p>
            </article>
            """
        }.joined(separator: "\n")

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>
          :root { color-scheme: light dark; --card: #8881; }
          body { font: 15px -apple-system, system-ui, sans-serif; margin: 0; padding: 24px; }
          header { display: flex; gap: 16px; align-items: baseline; flex-wrap: wrap; margin-bottom: 20px; }
          h1 { margin: 0; font-size: 28px; }
          input { font: inherit; padding: 8px 12px; border-radius: 10px; border: 1px solid #8886; min-width: 260px; }
          main { display: grid; grid-template-columns: repeat(auto-fill, minmax(240px, 1fr)); gap: 16px; }
          article { background: var(--card); border-radius: 16px; padding: 10px; }
          .media { display: grid; grid-template-columns: repeat(auto-fit, minmax(100px, 1fr)); gap: 4px; position: relative; }
          .media img, .media video { width: 100%; aspect-ratio: 1; object-fit: cover; border-radius: 10px; background: #8882; }
          .more { position: absolute; right: 8px; bottom: 8px; background: #000a; color: #fff; padding: 2px 8px; border-radius: 99px; }
          h3 { font-size: 15px; margin: 8px 2px 2px; } h3 a { color: inherit; text-decoration: none; }
          p { margin: 0 2px; color: #888; font-size: 13px; }
          .badge { border-radius: 99px; padding: 1px 7px; font-size: 11px; color: #fff; background: #a259ff; }
          .badge.removed { background: #f58a07; } .badge.deleted { background: #e5484d; }
          .count { color: #888; }
        </style>
        </head>
        <body>
        <header>
          <h1>\(escape(title))</h1>
          <span class="count" id="count"></span>
          <input id="search" type="search" placeholder="Search titles and communities" autofocus>
        </header>
        <main id="grid">
        \(cards)
        </main>
        <script>
          const cards = [...document.querySelectorAll('article')];
          const count = document.getElementById('count');
          const update = (query) => {
            let shown = 0;
            for (const card of cards) {
              const match = !query || card.dataset.search.includes(query);
              card.style.display = match ? '' : 'none';
              if (match) shown++;
            }
            count.textContent = shown + ' of ' + cards.length + ' posts';
          };
          document.getElementById('search').addEventListener('input', (e) => update(e.target.value.trim().toLowerCase()));
          update('');
        </script>
        <footer><p>Exported \(Date.now.formatted(date: .long, time: .shortened)) with Reddownloader.</p></footer>
        </body>
        </html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacing("&", with: "&amp;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }
}
