import Foundation

/// How the Visual Lab orders its grid when no "more like this" image is chosen.
enum VisualLabSort: String, CaseIterable, Identifiable {
    case newest, colorful, bright, dark, people

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .newest: "Newest"
        case .colorful: "Most Colorful"
        case .bright: "Brightest"
        case .dark: "Darkest"
        case .people: "Most Faces"
        }
    }

    func sorted(_ records: [VisualRecord]) -> [VisualRecord] {
        switch self {
        case .newest: records
        case .colorful: records.sorted { $0.colorfulness > $1.colorfulness }
        case .bright: records.sorted { $0.brightness > $1.brightness }
        case .dark: records.sorted { $0.brightness < $1.brightness }
        case .people: records.sorted { $0.faceCount > $1.faceCount }
        }
    }
}
