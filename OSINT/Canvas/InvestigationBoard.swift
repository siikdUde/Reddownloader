import Foundation
import Observation
import SwiftUI

/// Something on an investigation board.
nonisolated struct BoardNode: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case account, community, domain, note

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .account: "Account"
            case .community: "Community"
            case .domain: "Domain"
            case .note: "Note"
            }
        }

        var systemImage: String {
            switch self {
            case .account: "person.crop.circle.fill"
            case .community: "person.3.fill"
            case .domain: "globe"
            case .note: "note.text"
            }
        }

        var color: Color {
            switch self {
            case .account: .orange
            case .community: .blue
            case .domain: .green
            case .note: .yellow
            }
        }

        var prefix: String {
            switch self {
            case .account: "u/"
            case .community: "r/"
            case .domain, .note: ""
            }
        }
    }

    let id: String
    let kind: Kind
    var value: String
    var note = ""
    var x: Double
    var y: Double
    var isPinned = false

    var label: String { kind.prefix + value }

    static func makeID(_ kind: Kind, _ value: String) -> String {
        kind == .note ? "note:\(UUID().uuidString)" : "\(kind.rawValue):\(value.lowercased())"
    }
}

/// A labeled connection between two things on a board.
nonisolated struct BoardEdge: Identifiable, Codable, Hashable, Sendable {
    let from: String
    let to: String
    var label: String
    var weight: Double

    var id: String { from < to ? "\(from)|\(to)" : "\(to)|\(from)" }
}

nonisolated struct InvestigationBoard: Identifiable, Codable, Sendable {
    var id = UUID()
    var name: String
    var nodes: [BoardNode] = []
    var edges: [BoardEdge] = []
    var updated = Date.now

    /// Adds a node unless one with the same identity exists, and returns its ID.
    @discardableResult
    mutating func add(_ kind: BoardNode.Kind, _ value: String, near anchor: (x: Double, y: Double)? = nil, index: Int = 0, of count: Int = 1) -> String {
        let id = BoardNode.makeID(kind, value)
        if nodes.contains(where: { $0.id == id }) { return id }
        // New nodes fan out around what they came from, or start near the middle.
        let angle = Double(index) / Double(max(count, 1)) * 2 * .pi
        let radius = anchor == nil ? 0 : 170 + Double(count) * 4
        let center = anchor ?? (Double.random(in: -60...60), Double.random(in: -60...60))
        nodes.append(BoardNode(id: id, kind: kind, value: value, x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
        return id
    }

    mutating func connect(_ from: String, _ to: String, label: String, weight: Double = 1) {
        let edge = BoardEdge(from: from, to: to, label: label, weight: weight)
        if let index = edges.firstIndex(where: { $0.id == edge.id }) {
            edges[index].weight = max(edges[index].weight, weight)
            if !edges[index].label.contains(label) { edges[index].label += ", " + label }
        } else if from != to {
            edges.append(edge)
        }
    }

    mutating func remove(_ id: String) {
        nodes.removeAll { $0.id == id }
        edges.removeAll { $0.from == id || $0.to == id }
    }

    /// Force-directed layout (Fruchterman–Reingold): connected nodes pull together, all nodes push
    /// apart, and pinned nodes stay where they were placed.
    mutating func layOut(iterations: Int = 300) {
        guard nodes.count > 1 else { return }
        let area = Double(nodes.count) * 40_000
        let k = (area / Double(nodes.count)).squareRoot()
        var positions = nodes.map { (x: $0.x, y: $0.y) }
        let index = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        var temperature = k * 2
        for _ in 0..<iterations {
            var shift = [(x: Double, y: Double)](repeating: (0, 0), count: nodes.count)
            for a in nodes.indices {
                for b in nodes.indices where b > a {
                    var dx = positions[a].x - positions[b].x
                    var dy = positions[a].y - positions[b].y
                    if dx == 0 && dy == 0 { dx = 0.1; dy = 0.1 }
                    let distance = max((dx * dx + dy * dy).squareRoot(), 0.01)
                    let force = k * k / distance
                    shift[a].x += dx / distance * force; shift[a].y += dy / distance * force
                    shift[b].x -= dx / distance * force; shift[b].y -= dy / distance * force
                }
            }
            for edge in edges {
                guard let a = index[edge.from], let b = index[edge.to] else { continue }
                let dx = positions[a].x - positions[b].x
                let dy = positions[a].y - positions[b].y
                let distance = max((dx * dx + dy * dy).squareRoot(), 0.01)
                let force = distance * distance / k
                shift[a].x -= dx / distance * force; shift[a].y -= dy / distance * force
                shift[b].x += dx / distance * force; shift[b].y += dy / distance * force
            }
            for i in nodes.indices where !nodes[i].isPinned {
                let length = max((shift[i].x * shift[i].x + shift[i].y * shift[i].y).squareRoot(), 0.01)
                positions[i].x += shift[i].x / length * min(length, temperature)
                positions[i].y += shift[i].y / length * min(length, temperature)
            }
            temperature *= 0.97
        }
        for i in nodes.indices {
            nodes[i].x = positions[i].x
            nodes[i].y = positions[i].y
        }
    }
}

/// Saved boards, kept in Application Support.
@Observable
final class BoardStore {
    private(set) var boards: [InvestigationBoard] = []
    private static let fileName = "boards.json"

    init() {
        boards = ResearchCache.load([InvestigationBoard].self, from: Self.fileName) ?? []
    }

    func save(_ board: InvestigationBoard) {
        var board = board
        board.updated = .now
        if let index = boards.firstIndex(where: { $0.id == board.id }) {
            boards[index] = board
        } else {
            boards.append(board)
        }
        ResearchCache.save(boards, to: Self.fileName)
    }

    func delete(_ id: InvestigationBoard.ID) {
        boards.removeAll { $0.id == id }
        ResearchCache.save(boards, to: Self.fileName)
    }
}
