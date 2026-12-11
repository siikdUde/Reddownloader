import Foundation

/// A web service that finds other copies of an image from its address: reposts, the original
/// source, and the same photo on other sites.
nonisolated enum ReverseSearchEngine: String, CaseIterable, Identifiable, Sendable {
    case googleLens
    case bing
    case yandex
    case tinEye
    case sauceNAO

    var id: Self { self }

    var title: String {
        switch self {
        case .googleLens: "Google Lens"
        case .bing: "Bing"
        case .yandex: "Yandex"
        case .tinEye: "TinEye"
        case .sauceNAO: "SauceNAO"
        }
    }

    var strength: LocalizedStringResource {
        switch self {
        case .googleLens: "Products, places, and visually similar photos"
        case .bing: "Broad web coverage"
        case .yandex: "Best at finding the same face or scene elsewhere"
        case .tinEye: "Exact and edited copies, with first-seen dates"
        case .sauceNAO: "Art and anime sources"
        }
    }

    func searchURL(for image: URL) -> URL? {
        let encoded = image.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? image.absoluteString
        let address = switch self {
        case .googleLens: "https://lens.google.com/uploadbyurl?url=\(encoded)"
        case .bing: "https://www.bing.com/images/search?view=detailv2&iss=sbi&form=SBIVSP&q=imgurl:\(encoded)"
        case .yandex: "https://yandex.com/images/search?rpt=imageview&url=\(encoded)"
        case .tinEye: "https://tineye.com/search?url=\(encoded)"
        case .sauceNAO: "https://saucenao.com/search.php?url=\(encoded)"
        }
        return URL(string: address)
    }
}

/// A post with an image that can be searched for by address.
nonisolated struct SearchableImage: Identifiable, Hashable, Sendable {
    let id: String
    let linkID: PostLink.ID
    let imageURL: URL
    let title: String
    let subreddit: String?
    let created: Date?

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif"]
    private static let imageHosts: Set<String> = ["i.redd.it", "i.imgur.com", "preview.redd.it"]

    /// Every still image in the job that has a public address, including archived gallery images.
    @MainActor
    static func all(from links: [PostLink]) -> [SearchableImage] {
        var images: [SearchableImage] = []
        var seen = Set<URL>()
        for link in links {
            let candidates = [MediaHost.directURL(for: link.url)] + (link.redditPost?.archivedMediaURLs ?? [])
            for url in candidates where isStillImage(url) && seen.insert(url).inserted {
                images.append(SearchableImage(
                    id: url.absoluteString,
                    linkID: link.id,
                    imageURL: url,
                    title: link.displayTitle,
                    subreddit: link.redditPost?.subreddit,
                    created: link.redditPost?.created
                ))
            }
        }
        return images
    }

    private static func isStillImage(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        let pathExtension = url.pathExtension.lowercased()
        if MediaHost.isVideo(url) { return false }
        return imageExtensions.contains(pathExtension) || (imageHosts.contains(host) && pathExtension.isEmpty)
    }
}
