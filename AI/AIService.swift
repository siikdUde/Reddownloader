import Foundation
import FoundationModels

/// Sends a conversation to whichever local model is chosen in Settings and streams the answer.
nonisolated enum AIService {
    /// How much of a profile each provider can take in. Apple's on-device model has a small
    /// context, so it gets fewer titles; Ollama models get a large window.
    static func titleLimit(for provider: AIProvider) -> Int {
        provider == .apple ? 40 : 400
    }

    private static let ollamaContextLength = 32_768

    struct Configuration: Sendable {
        let provider: AIProvider
        let ollamaServer: String
        let ollamaModel: String

        static var current: Configuration {
            let defaults = UserDefaults.standard
            return Configuration(
                provider: AIProvider(rawValue: defaults.string(forKey: AppPreferences.aiProviderKey) ?? "") ?? .ollama,
                ollamaServer: defaults.string(forKey: AppPreferences.ollamaServerKey) ?? OllamaClient.defaultServer,
                ollamaModel: defaults.string(forKey: AppPreferences.ollamaModelKey) ?? ""
            )
        }

        /// What to show beside AI answers, e.g. "qwen3:14b via Ollama".
        var modelDescription: String {
            switch provider {
            case .ollama: String(localized: "\(ollamaModel) via Ollama")
            case .apple: String(localized: "Apple Intelligence")
            }
        }
    }

    enum AIServiceError: LocalizedError {
        case noModelChosen
        case appleUnavailable(String)

        var errorDescription: String? {
            switch self {
            case .noModelChosen:
                String(localized: "Choose or download an Ollama model in Settings › AI first.")
            case .appleUnavailable(let reason):
                reason
            }
        }
    }

    /// Streams the reply to `messages`, one piece of text at a time.
    static func stream(system: String, messages: [AIChatMessage], configuration: Configuration = .current) -> AsyncThrowingStream<String, any Error> {
        switch configuration.provider {
        case .ollama:
            guard !configuration.ollamaModel.isEmpty else {
                return AsyncThrowingStream { $0.finish(throwing: AIServiceError.noModelChosen) }
            }
            return OllamaClient(server: configuration.ollamaServer)
                .chat(model: configuration.ollamaModel, system: system, messages: messages, contextLength: ollamaContextLength)
        case .apple:
            return appleStream(system: system, messages: messages)
        }
    }

    /// Apple's model streams whole snapshots of its answer so far; this passes on just the new text.
    private static func appleStream(system: String, messages: [AIChatMessage]) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                if let reason = ProfileSummarizer.unavailableReason {
                    continuation.finish(throwing: AIServiceError.appleUnavailable(reason))
                    return
                }
                // The conversation so far goes into the prompt, since each call starts a new session.
                let history = messages.dropLast().map { "\($0.role == .user ? "User" : "Assistant"): \($0.text)" }.joined(separator: "\n\n")
                let question = messages.last?.text ?? ""
                let prompt = history.isEmpty ? question : "\(history)\n\nUser: \(question)"

                do {
                    let session = LanguageModelSession(instructions: system)
                    var sent = ""
                    for try await snapshot in session.streamResponse(to: prompt) {
                        let full = snapshot.content
                        if full.hasPrefix(sent) {
                            continuation.yield(String(full.dropFirst(sent.count)))
                        }
                        sent = full
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
