import Foundation

nonisolated enum ExtractionScope: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Every image referenced by the post page.
    case allImages

    /// Only the page's preview image (`og:image` / `twitter:image`).
    case previewOnly

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .allImages: "All images on the page"
        case .previewOnly: "Main preview image only"
        }
    }
}
