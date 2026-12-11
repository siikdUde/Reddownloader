import Foundation

/// The sections of a case.
enum CaseTab: String, CaseIterable, Identifiable {
    case members, matrix, timeline, evidence, notes

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .members: "Members"
        case .matrix: "Likeness"
        case .timeline: "Timeline"
        case .evidence: "Evidence"
        case .notes: "Notes"
        }
    }

    var systemImage: String {
        switch self {
        case .members: "person.3"
        case .matrix: "square.grid.3x3.fill"
        case .timeline: "chart.xyaxis.line"
        case .evidence: "pin"
        case .notes: "note.text"
        }
    }
}
