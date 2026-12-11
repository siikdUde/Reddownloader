import Foundation

/// A named investigation that groups several Reddit users with notes and pinned evidence.
nonisolated struct InvestigationCase: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var created = Date.now
    var notes = ""
    /// Lowercased usernames, in the order they were added.
    var members: [String] = []
    var evidence: [EvidenceItem] = []
}
