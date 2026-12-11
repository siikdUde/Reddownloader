import Foundation

/// Which media the gallery shows.
enum GalleryKind: String, CaseIterable, Identifiable {
    case all, images, videos

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .all: "All"
        case .images: "Images"
        case .videos: "Videos"
        }
    }
}
