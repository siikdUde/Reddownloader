import Foundation

/// One message in a conversation with the AI Analyst.
nonisolated struct AIChatMessage: Identifiable, Hashable, Sendable {
    enum Role: String, Sendable {
        case user, assistant
    }

    let id = UUID()
    let role: Role
    var text: String
}
