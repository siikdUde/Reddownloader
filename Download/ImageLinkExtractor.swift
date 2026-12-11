import Foundation

/// Pulls image URLs out of a post page's HTML.
nonisolated enum ImageLinkExtractor {
    static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "avif", "heic", "heif", "bmp", "tif", "tiff"
    ]

    private static let relevantTags: Set<String> = ["base", "meta", "link", "img", "source", "a"]

    private static let previewKeys: Set<String> = [
        "og:image", "og:image:url", "og:image:secure_url",
        "twitter:image", "twitter:image:src", "image", "thumbnailurl"
    ]

    /// Lazy-loading attributes are checked before `src`, which often holds a placeholder.
    private static let sourceAttributes = [
        "data-src", "data-original", "data-lazy-src", "data-full-src", "data-hi-res-src", "src"
    ]

    private static let excludedExtensions: Set<String> = ["svg", "ico"]

    static func imageURLs(inHTML html: String, pageURL: URL, scope: ExtractionScope, scanScripts: Bool) -> [URL] {
        var baseURL = pageURL
        var previews: [String] = []
        var images: [String] = []

        let tagPattern = #/<(?<name>[A-Za-z]+)(?<attributes>[^>]*)>/#

        for match in html.matches(of: tagPattern) {
            let name = match.output.name.lowercased()
            guard relevantTags.contains(name) else { continue }
            let attributes = parseAttributes(match.output.attributes)

            switch name {
            case "base":
                if let href = attributes["href"], let url = URL(string: decodeEntities(href), relativeTo: pageURL) {
                    baseURL = url.absoluteURL
                }

            case "meta":
                let key = (attributes["property"] ?? attributes["name"] ?? attributes["itemprop"])?.lowercased()
                if let key, previewKeys.contains(key), let content = attributes["content"] {
                    previews.append(content)
                }

            case "link":
                if attributes["rel"]?.lowercased().contains("image_src") == true, let href = attributes["href"] {
                    previews.append(href)
                }

            case "img":
                let candidates = [
                    attributes["srcset"].flatMap(bestCandidate(inSrcset:)),
                    attributes["data-srcset"].flatMap(bestCandidate(inSrcset:))
                ] + sourceAttributes.map { attributes[$0] }

                let usable = candidates.compactMap { $0 }.first { !$0.isEmpty && !$0.hasPrefix("data:") }
                if let usable {
                    images.append(usable)
                }

            case "source":
                if let srcset = attributes["srcset"] ?? attributes["data-srcset"],
                   let best = bestCandidate(inSrcset: srcset) {
                    images.append(best)
                }

            case "a":
                if let href = attributes["href"], hasImageExtension(href) {
                    images.append(href)
                }

            default:
                break
            }
        }

        if scanScripts {
            images += scriptImageURLs(in: html)
        }

        let resolvedPreviews = resolve(previews, against: baseURL)
        let resolvedImages = resolve(images, against: baseURL)

        switch scope {
        case .previewOnly:
            if let preview = resolvedPreviews.first ?? resolvedImages.first {
                return [preview]
            }
            return []
        case .allImages:
            return deduplicated(resolvedPreviews + resolvedImages)
        }
    }

    static func hasImageExtension(_ string: String) -> Bool {
        guard let url = URL(string: string) else { return false }
        return imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Returns the highest-resolution candidate in a `srcset` attribute.
    /// Splits on whitespace rather than commas because CDN URLs often contain commas.
    static func bestCandidate(inSrcset srcset: String) -> String? {
        let tokens = srcset.split(whereSeparator: \.isWhitespace).map(String.init)
        var best: (url: String, score: Double)?
        var index = 0

        while index < tokens.count {
            var url = tokens[index]
            var score = 1.0

            if url.hasSuffix(",") {
                url.removeLast()
            } else if index + 1 < tokens.count, let value = descriptorValue(tokens[index + 1]) {
                score = value
                index += 1
            }

            if !url.isEmpty, score > (best?.score ?? -1) {
                best = (url, score)
            }
            index += 1
        }

        return best?.url
    }

    private static func descriptorValue(_ token: String) -> Double? {
        var token = token
        if token.hasSuffix(",") {
            token.removeLast()
        }
        guard let unit = token.last, unit == "w" || unit == "x" else { return nil }
        return Double(token.dropLast())
    }

    private static func parseAttributes(_ text: Substring) -> [String: String] {
        let pattern = #/(?<key>[A-Za-z_:][-A-Za-z0-9_:.]*)\s*=\s*(?:"(?<double>[^"]*)"|'(?<single>[^']*)'|(?<bare>[^\s"'=<>`]+))/#
        var result: [String: String] = [:]

        for match in text.matches(of: pattern) {
            let key = match.output.key.lowercased()
            let value = match.output.double ?? match.output.single ?? match.output.bare ?? ""
            if result[key] == nil {
                result[key] = String(value)
            }
        }

        return result
    }

    /// Finds image URLs inside inline scripts and JSON blobs, including `\/`-escaped ones.
    private static func scriptImageURLs(in html: String) -> [String] {
        let unescaped = html
            .replacing("\\/", with: "/")
            .replacing("\\u002F", with: "/")
            .replacing("\\u002f", with: "/")
            .replacing("\\u0026", with: "&")

        let pattern = #/https?:\/\/[^"'\s<>()\\]+?\.(?:jpe?g|png|webp|gif|avif)(?:\?[^"'\s<>()\\]*)?/#.ignoresCase()
        return unescaped.matches(of: pattern).map { String($0.output) }
    }

    private static func resolve(_ strings: [String], against baseURL: URL) -> [URL] {
        strings.compactMap { string in
            let cleaned = decodeEntities(string).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !cleaned.hasPrefix("data:"), !cleaned.hasPrefix("javascript:") else {
                return nil
            }
            guard let url = URL(string: cleaned, relativeTo: baseURL)?.absoluteURL, url.isWebURL else {
                return nil
            }
            guard !excludedExtensions.contains(url.pathExtension.lowercased()) else {
                return nil
            }
            return url
        }
    }

    private static func deduplicated(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert($0.absoluteString).inserted }
    }

    private static func decodeEntities(_ string: String) -> String {
        guard string.contains("&") else { return string }
        return string
            .replacing("&quot;", with: "\"")
            .replacing("&#39;", with: "'")
            .replacing("&#x27;", with: "'")
            .replacing("&#x2F;", with: "/")
            .replacing("&#47;", with: "/")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&amp;", with: "&")
    }
}
