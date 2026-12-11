import Foundation

nonisolated struct HostCount: Identifiable, Hashable, Sendable {
    let host: String
    let count: Int

    var id: String { host }
}
