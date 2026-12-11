import FoundationModels
import SwiftUI

/// A summary of the profile written by the local AI chosen in Settings: an Ollama model, or
/// Apple Intelligence. The text appears live as it's written.
struct AISummaryCard: View {
    let stats: ProfileStats

    @Environment(DownloadSession.self) private var session
    @AppStorage(AppPreferences.aiProviderKey) private var provider = AIProvider.ollama

    /// Apple Intelligence's structured summary.
    @State private var summary: ProfileSummary.PartiallyGenerated?
    /// An Ollama model's Markdown summary.
    @State private var writtenSummary = ""
    @State private var isGenerating = false
    @State private var failure: String?
    @State private var generation: Task<Void, Never>?

    private static let ollamaPrompt = """
        Summarize this Reddit account for the person who downloaded it. Use exactly these bold \
        headings, each followed by two to four sentences or short bullets: **Overview**, \
        **Main interests**, **Posting rhythm**, **What changed over time**, **Things worth a closer look**.
        """

    var body: some View {
        InsightCard(title: "Summary", systemImage: provider == .apple ? "apple.intelligence" : "cpu") {
            VStack(alignment: .leading, spacing: 10) {
                content

                Text("Written by \(AIService.Configuration.current.modelDescription), on your own hardware.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .animation(Theme.animation, value: isGenerating)
        }
        .onDisappear {
            generation?.cancel()
        }
    }

    @ViewBuilder
    private var content: some View {
        if provider == .apple, let reason = ProfileSummarizer.unavailableReason {
            Text(reason)
                .foregroundStyle(.secondary)
        } else if let summary, provider == .apple {
            SummaryContent(summary: summary)
            regenerateButton
        } else if !writtenSummary.isEmpty, provider == .ollama {
            Text(Self.markdown(writtenSummary))
                .textSelection(.enabled)
                .contentTransition(.opacity)
            regenerateButton
        } else if let failure {
            Text(failure)
                .foregroundStyle(.secondary)
            Button("Try Again", systemImage: "arrow.clockwise", action: generate)
                .buttonStyle(.borderless)
        } else if isGenerating {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Reading the profile…")
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Get a written overview of what u/\(stats.username) posts about, when, and what stands out.")
                .foregroundStyle(.secondary)
            Button("Summarize Profile", systemImage: "sparkles", action: generate)
                .buttonStyle(.glassProminent)
        }
    }

    @ViewBuilder
    private var regenerateButton: some View {
        if isGenerating {
            Button("Stop", systemImage: "stop.fill") {
                generation?.cancel()
            }
            .buttonStyle(.borderless)
        } else {
            Button("Write Again", systemImage: "arrow.clockwise", action: generate)
                .buttonStyle(.borderless)
        }
    }

    private func generate() {
        generation?.cancel()
        generation = Task {
            switch provider {
            case .apple: await streamApple()
            case .ollama: await streamOllama()
            }
        }
    }

    private func streamOllama() async {
        guard let profile = session.profile else { return }
        isGenerating = true
        failure = nil
        writtenSummary = ""
        defer { isGenerating = false }

        let briefing = await Self.briefing(for: profile)
        let system = ProfileDossier.analystInstructions + "\n\n" + briefing
        do {
            for try await piece in AIService.stream(system: system, messages: [AIChatMessage(role: .user, text: Self.ollamaPrompt)]) {
                writtenSummary += piece
            }
        } catch is CancellationError {
        } catch {
            if writtenSummary.isEmpty {
                failure = error.localizedDescription
            }
        }
    }

    private func streamApple() async {
        isGenerating = true
        failure = nil
        summary = nil
        defer { isGenerating = false }

        let session = LanguageModelSession(instructions: ProfileSummarizer.instructions)
        let stream = session.streamResponse(to: ProfileSummarizer.prompt(for: stats), generating: ProfileSummary.self)
        do {
            for try await snapshot in stream {
                withAnimation(Theme.animation) {
                    summary = snapshot.content
                }
            }
        } catch LanguageModelError.guardrailViolation {
            summary = nil
            failure = String(localized: "Apple Intelligence can’t summarize this profile’s content.")
        } catch is CancellationError {
        } catch {
            summary = nil
            failure = error.localizedDescription
        }
    }

    /// Builds the briefing away from the main actor; big profiles have thousands of posts.
    @concurrent
    private static func briefing(for profile: RedditProfile) async -> String {
        ProfileDossier.briefing(for: profile, titleLimit: AIService.titleLimit(for: .ollama))
    }

    /// Bold, italics, and links from Markdown, keeping the model's line breaks.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
