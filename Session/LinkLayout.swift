import Foundation

/// How a job's posts are shown: as thumbnail cards or as a table.
nonisolated enum LinkLayout: String, CaseIterable, Identifiable, Sendable {
    case grid
    case table

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .grid: "Grid"
        case .table: "Table"
        }
    }

    var systemImage: String {
        switch self {
        case .grid: "square.grid.3x2"
        case .table: "list.bullet.rectangle"
        }
    }
}
