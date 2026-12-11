import Foundation

/// Finds every http(s) link inside a CSV cell, which may hold one URL or several.
nonisolated struct LinkDetector {
    private let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    func urls(in text: String) -> [URL] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Fast path for the common case of a cell containing exactly one URL.
        let hasSeparators = trimmed.contains { $0.isWhitespace || $0 == ";" || $0 == "|" }
        if !hasSeparators, let url = URL(string: trimmed), url.isWebURL {
            return [url]
        }

        guard let detector else { return [] }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return detector.matches(in: trimmed, range: range)
            .compactMap(\.url)
            .filter(\.isWebURL)
    }
}
