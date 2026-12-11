import CoreGraphics
import Foundation

/// A force-directed layout: every node pushes the others away, links pull their ends together,
/// and a gentle pull to the middle keeps the graph on screen. Positions run from 0 to 1.
nonisolated struct ForceLayout: Sendable {
    var positions: [CGPoint]
    /// Nodes the user has dragged stay where they were dropped.
    var pinned: Set<Int> = []
    private var temperature = 0.1

    init(nodeCount: Int) {
        // Start on a circle so the first frames unfold evenly.
        positions = (0..<nodeCount).map { index in
            let angle = Double(index) / Double(max(nodeCount, 1)) * 2 * .pi
            return CGPoint(x: 0.5 + cos(angle) * 0.3, y: 0.5 + sin(angle) * 0.3)
        }
    }

    var isSettled: Bool {
        temperature < 0.002
    }

    /// Wakes the simulation after a drag so the other nodes make room.
    mutating func reheat() {
        temperature = max(temperature, 0.04)
    }

    mutating func step(edges: [CommunityGraph.Edge], maxWeight: Int) {
        let count = positions.count
        guard count > 1 else { return }
        let ideal = 0.9 / Double(count).squareRoot()
        var shifts = Array(repeating: CGPoint.zero, count: count)

        for first in 0..<count {
            for second in (first + 1)..<count {
                var dx = positions[first].x - positions[second].x
                var dy = positions[first].y - positions[second].y
                var distance = (dx * dx + dy * dy).squareRoot()
                if distance < 0.0001 {
                    dx = 0.001 * Double(first - second)
                    dy = 0.001
                    distance = 0.0015
                }
                let push = ideal * ideal / distance
                shifts[first].x += dx / distance * push
                shifts[first].y += dy / distance * push
                shifts[second].x -= dx / distance * push
                shifts[second].y -= dy / distance * push
            }
        }

        for edge in edges {
            let dx = positions[edge.from].x - positions[edge.to].x
            let dy = positions[edge.from].y - positions[edge.to].y
            let distance = max((dx * dx + dy * dy).squareRoot(), 0.0001)
            let strength = 0.4 + Double(edge.sharedWeeks) / Double(maxWeight)
            let pull = distance * distance / ideal * strength
            shifts[edge.from].x -= dx / distance * pull
            shifts[edge.from].y -= dy / distance * pull
            shifts[edge.to].x += dx / distance * pull
            shifts[edge.to].y += dy / distance * pull
        }

        for index in 0..<count where !pinned.contains(index) {
            shifts[index].x += (0.5 - positions[index].x) * 0.6
            shifts[index].y += (0.5 - positions[index].y) * 0.6
            let length = max((shifts[index].x * shifts[index].x + shifts[index].y * shifts[index].y).squareRoot(), 0.0001)
            let move = min(length, temperature)
            positions[index].x = min(max(positions[index].x + shifts[index].x / length * move, 0.05), 0.95)
            positions[index].y = min(max(positions[index].y + shifts[index].y / length * move, 0.05), 0.95)
        }
        temperature *= 0.97
    }
}
