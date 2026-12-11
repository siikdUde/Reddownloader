import Foundation

/// Which model writes profile summaries and answers questions in the AI Analyst. Both run
/// locally: nothing about a profile is sent to an online AI service.
nonisolated enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    /// An open model running in Ollama on this Mac, or on another Mac on the network.
    case ollama
    /// Apple Intelligence's built-in model.
    case apple

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .ollama: "Ollama (local models)"
        case .apple: "Apple Intelligence"
        }
    }
}
