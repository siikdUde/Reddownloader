import SwiftUI

/// A conversation with the local AI about the open profile. The AI gets a briefing with the
/// profile's numbers, Behavior Profile, Investigation findings, and post titles.
struct AnalystPanel: View {
    @Environment(DownloadSession.self) private var session
    @AppStorage(AppPreferences.aiProviderKey) private var provider = AIProvider.ollama

    @State private var messages: [AIChatMessage] = []
    @State private var draft = ""
    @State private var briefing: String?
    @State private var answer: Task<Void, Never>?
    @State private var failure: String?
    @FocusState private var isInputFocused: Bool

    private static let suggestions: [LocalizedStringResource] = [
        "What is this account mostly about?",
        "How has their activity changed over time?",
        "What did they delete or have removed, and is there a pattern?",
        "Does anything suggest automated or spam posting?",
        "Summarize their busiest communities in a table.",
        "What would you look at more closely, and why?"
    ]

    private var isAnswering: Bool {
        answer != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if messages.isEmpty {
                        welcome
                    }
                    ForEach(messages) { message in
                        AnalystMessageView(message: message, isStreaming: isAnswering && message.id == messages.last?.id)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
                .padding()
                .animation(Theme.animation, value: messages.count)
            }
            .defaultScrollAnchor(.bottom)

            Divider()
            inputBar
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Conversation", systemImage: "square.and.pencil", action: reset)
                    .disabled(messages.isEmpty || isAnswering)
            }
        }
        .task(id: session.profile?.username) {
            guard let profile = session.profile else { return }
            briefing = await Self.makeBriefing(for: profile, provider: provider)
            isInputFocused = true
        }
        .onDisappear {
            answer?.cancel()
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Ask about u/\(session.profile?.username ?? "")", systemImage: "bubble.left.and.text.bubble.right")
                .font(.title2)
                .bold()
            Text("Answers come from \(AIService.Configuration.current.modelDescription) running on your own hardware, using this profile’s statistics, history, and up to \(AIService.titleLimit(for: provider)) post titles.")
                .foregroundStyle(.secondary)
            FlowLayout(spacing: 8) {
                ForEach(Self.suggestions, id: \.key) { suggestion in
                    Button(String(localized: suggestion)) {
                        send(String(localized: suggestion))
                    }
                    .buttonStyle(.glass)
                    .disabled(briefing == nil)
                }
            }
        }
        .padding(.bottom, 8)
        .staggeredEntrance(0)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask a question about this profile", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .focused($isInputFocused)
                .onSubmit { send(draft) }
                .padding(10)
                .background(.quinary, in: .rect(cornerRadius: 12))

            if isAnswering {
                Button("Stop", systemImage: "stop.circle.fill") {
                    answer?.cancel()
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
            } else {
                Button("Send", systemImage: "arrow.up.circle.fill") {
                    send(draft)
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .buttonStyle(.borderless)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || briefing == nil)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding()
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isAnswering, let briefing else { return }
        draft = ""
        failure = nil
        messages.append(AIChatMessage(role: .user, text: question))
        let history = messages
        messages.append(AIChatMessage(role: .assistant, text: ""))
        let system = ProfileDossier.analystInstructions + "\n\nBRIEFING\n" + briefing

        answer = Task {
            do {
                for try await piece in AIService.stream(system: system, messages: history) {
                    if let last = messages.indices.last {
                        messages[last].text += piece
                    }
                }
            } catch is CancellationError {
            } catch {
                failure = error.localizedDescription
            }
            // An answer that never started is removed rather than left empty.
            if messages.last?.role == .assistant, messages.last?.text.isEmpty == true {
                messages.removeLast()
            }
            answer = nil
        }
    }

    private func reset() {
        answer?.cancel()
        messages = []
        failure = nil
    }

    @concurrent
    private static func makeBriefing(for profile: RedditProfile, provider: AIProvider) async -> String {
        ProfileDossier.briefing(for: profile, titleLimit: AIService.titleLimit(for: provider))
    }
}
