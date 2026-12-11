import SwiftUI

/// The user's communities as a living network. Nodes settle into place, bigger for busier
/// communities; hover to highlight a community's links, drag nodes to rearrange, click for details.
struct CommunityNetworkPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var graph: CommunityGraph?
    @State private var layout = ForceLayout(nodeCount: 0)
    @State private var size = CGSize.zero
    @State private var hovered: Int?
    @State private var selected: Int?
    @State private var dragging: Int?
    @State private var simulation: Task<Void, Never>?

    var body: some View {
        Group {
            if let graph, !graph.nodes.isEmpty {
                HStack(spacing: 0) {
                    canvas(graph)
                    if let selected, graph.nodes.indices.contains(selected) {
                        Divider()
                        CommunityDetailCard(graph: graph, node: selected)
                            .frame(width: 260)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(Theme.animation, value: selected)
            } else if graph != nil {
                ContentUnavailableView("No Communities", systemImage: "point.3.connected.trianglepath.dotted", description: Text("This profile has no posts with a subreddit."))
            } else {
                ProgressView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Shuffle Layout", systemImage: "shuffle", action: shuffle)
                    .disabled(graph == nil)
            }
        }
        .task {
            guard let profile = session.profile else { return }
            let built = CommunityGraph(profile: profile)
            graph = built
            layout = ForceLayout(nodeCount: built.nodes.count)
            runSimulation()
        }
        .onDisappear {
            simulation?.cancel()
        }
    }

    private func canvas(_ graph: CommunityGraph) -> some View {
        let focus = hovered ?? selected
        let neighbors = Set(focus.map { node in graph.neighbors(of: node).map(\.node.id) } ?? [])

        return Canvas { context, canvasSize in
            func point(_ index: Int) -> CGPoint {
                CGPoint(x: layout.positions[index].x * canvasSize.width, y: layout.positions[index].y * canvasSize.height)
            }

            for edge in graph.edges {
                let isLit = focus == nil || edge.from == focus || edge.to == focus
                var path = Path()
                path.move(to: point(edge.from))
                path.addLine(to: point(edge.to))
                let weight = Double(edge.sharedWeeks) / Double(graph.maxWeight)
                context.stroke(path, with: .color(Theme.redditTint.opacity(isLit ? 0.15 + 0.6 * weight : 0.04)), lineWidth: 1 + 5 * weight)
            }

            for node in graph.nodes {
                let center = point(node.id)
                let radius = radius(for: node, in: graph)
                let isLit = focus == nil || focus == node.id || neighbors.contains(node.id)
                let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                if focus == node.id {
                    context.fill(Path(ellipseIn: CGRect(x: center.x - radius - 6, y: center.y - radius - 6, width: radius * 2 + 12, height: radius * 2 + 12)),
                                 with: .color(Theme.redditTint.opacity(0.25)))
                }
                context.fill(circle, with: .color(Theme.redditTint.opacity(isLit ? 0.9 : 0.25)))
                context.stroke(circle, with: .color(.white.opacity(isLit ? 0.8 : 0.2)), lineWidth: 1.5)

                let label = context.resolve(Text("r/\(node.name)").font(.caption).bold().foregroundStyle(isLit ? Color.primary : Color.secondary.opacity(0.5)))
                context.draw(label, at: CGPoint(x: center.x, y: center.y + radius + 9), anchor: .top)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .contentShape(.rect)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): hovered = node(at: location, in: graph)
            case .ended: hovered = nil
            }
        }
        .gesture(dragGesture(graph))
        .animation(.snappy(duration: 0.2), value: hovered)
        .accessibilityElement()
        .accessibilityLabel("Community network")
        .accessibilityValue(Text("\(graph.nodes.count) communities, \(graph.edges.count) links. Strongest: \(strongestLinkDescription(graph))"))
    }

    private func dragGesture(_ graph: CommunityGraph) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragging == nil {
                    dragging = node(at: value.startLocation, in: graph)
                }
                guard let dragging, size.width > 0, size.height > 0 else { return }
                layout.positions[dragging] = CGPoint(
                    x: min(max(value.location.x / size.width, 0.03), 0.97),
                    y: min(max(value.location.y / size.height, 0.03), 0.97)
                )
                layout.pinned.insert(dragging)
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                if moved < 4 {
                    selected = node(at: value.location, in: graph)
                }
                if dragging != nil {
                    layout.reheat()
                    runSimulation()
                }
                dragging = nil
            }
    }

    private func node(at location: CGPoint, in graph: CommunityGraph) -> Int? {
        guard size.width > 0 else { return nil }
        return graph.nodes.first { node in
            let center = CGPoint(x: layout.positions[node.id].x * size.width, y: layout.positions[node.id].y * size.height)
            return hypot(location.x - center.x, location.y - center.y) <= radius(for: node, in: graph) + 6
        }?.id
    }

    private func radius(for node: CommunityGraph.Node, in graph: CommunityGraph) -> Double {
        8 + 22 * (Double(node.count) / Double(graph.maxCount)).squareRoot()
    }

    /// Runs the layout until it settles, a frame at a time so the graph visibly unfolds.
    private func runSimulation() {
        guard let graph else { return }
        simulation?.cancel()
        if reduceMotion {
            for _ in 0..<300 where !layout.isSettled {
                layout.step(edges: graph.edges, maxWeight: graph.maxWeight)
            }
            return
        }
        simulation = Task {
            while !Task.isCancelled, !layout.isSettled {
                layout.step(edges: graph.edges, maxWeight: graph.maxWeight)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func shuffle() {
        guard let graph else { return }
        layout = ForceLayout(nodeCount: graph.nodes.count)
        for index in layout.positions.indices {
            layout.positions[index] = CGPoint(x: .random(in: 0.15...0.85), y: .random(in: 0.15...0.85))
        }
        runSimulation()
    }

    private func strongestLinkDescription(_ graph: CommunityGraph) -> String {
        guard let edge = graph.edges.max(by: { $0.sharedWeeks < $1.sharedWeeks }) else { return String(localized: "none") }
        return String(localized: "r/\(graph.nodes[edge.from].name) and r/\(graph.nodes[edge.to].name), \(edge.sharedWeeks) shared weeks")
    }
}
