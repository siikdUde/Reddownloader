import Foundation

/// A small RFC 4180-style CSV parser that handles quoted fields, escaped quotes,
/// embedded newlines, CRLF line endings, and comma/semicolon/tab delimiters.
nonisolated enum CSVParser {
    static func parse(_ text: String) -> [[String]] {
        var text = Substring(text)
        if text.first == "\u{FEFF}" {
            text = text.dropFirst()
        }

        let delimiter = detectDelimiter(in: text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]

            if inQuotes {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        // A doubled quote inside a quoted field is a literal quote.
                        field.append("\"")
                        index = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"" where field.isEmpty:
                    inQuotes = true
                case delimiter:
                    row.append(field)
                    field = ""
                case "\n", "\r", "\r\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                default:
                    field.append(character)
                }
            }

            index = text.index(after: index)
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows.filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    /// Picks whichever of comma, semicolon, or tab appears most often in the header line.
    private static func detectDelimiter(in text: Substring) -> Character {
        let headerLine = text.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let candidates: [Character] = [",", ";", "\t"]
        let counts = candidates.map { candidate in
            (candidate, headerLine.count { $0 == candidate })
        }
        guard let best = counts.max(by: { $0.1 < $1.1 }), best.1 > 0 else {
            return ","
        }
        return best.0
    }
}
