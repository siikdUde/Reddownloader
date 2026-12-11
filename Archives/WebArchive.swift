import SwiftUI

/// Public web archives the app can search for copies of a page or image. Each is independent:
/// one being slow or offline never stops the others.
nonisolated enum WebArchive: String, CaseIterable, Identifiable, Codable, Sendable {
    case wayback
    case ukWebArchive
    case arquivo
    case commonCrawl
    case memento

    var id: Self { self }

    var title: String {
        switch self {
        case .wayback: "Wayback Machine"
        case .ukWebArchive: "UK Web Archive"
        case .arquivo: "Arquivo.pt"
        case .commonCrawl: "Common Crawl"
        case .memento: "Memento (all archives)"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .wayback: "The Internet Archive: the largest collection, back to 1996"
        case .ukWebArchive: "The British Library’s archive of UK and wider web pages"
        case .arquivo: "Portugal’s national archive, which also keeps many international sites"
        case .commonCrawl: "Monthly crawls of billions of pages, used for research"
        case .memento: "One search across dozens of national and institutional archives"
        }
    }

    var systemImage: String {
        switch self {
        case .wayback: "building.columns"
        case .ukWebArchive: "crown"
        case .arquivo: "archivebox"
        case .commonCrawl: "spider"
        case .memento: "globe.europe.africa"
        }
    }

    var tint: Color {
        switch self {
        case .wayback: .blue
        case .ukWebArchive: .purple
        case .arquivo: .green
        case .commonCrawl: .orange
        case .memento: .teal
        }
    }

    /// Whether copies can be downloaded byte for byte through the `id_` replay form.
    var canRecover: Bool {
        switch self {
        case .wayback, .ukWebArchive, .arquivo, .memento: true
        case .commonCrawl: false
        }
    }
}
