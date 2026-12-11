import SwiftUI

/// Which sites a CSV's links point to.
struct HostChart: View {
    let hosts: [HostCount]

    var body: some View {
        RankedBarChart(
            items: hosts.prefix(10).map { (name: $0.host, count: $0.count) },
            tint: Theme.csvTint
        )
    }
}
