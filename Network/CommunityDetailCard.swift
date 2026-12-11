import SwiftUI

/// Details for the community chosen in the network: how much the user posted there, when, and
/// which other communities they were active in during the same weeks.
struct CommunityDetailCard: View {
    let graph: CommunityGraph
    let node: Int

    var body: some View {
        let community = graph.nodes[node]
        let neighbors = graph.neighbors(of: node)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("r/\(community.name)")
                        .font(.title3)
                        .bold()
                    Text("\(community.count) posts")
                        .foregroundStyle(.secondary)
                    if let first = community.first, let last = community.last {
                        Text("\(IntelFormat.day(first)) – \(IntelFormat.day(last))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Active in the same weeks")
                    .font(.headline)
                if neighbors.isEmpty {
                    Text("Never posted here in the same week as another top community.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(neighbors.prefix(12), id: \.node.id) { neighbor in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("r/\(neighbor.node.name)")
                            Spacer()
                            Text("\(neighbor.weeks) wk")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        IntelMeter(value: Double(neighbor.weeks) / Double(graph.maxWeight), tint: Theme.redditTint)
                    }
                }
            }
            .padding()
            .id(node)
            .transition(.opacity)
        }
    }
}
