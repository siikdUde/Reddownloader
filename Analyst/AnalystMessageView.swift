import SwiftUI

/// One message in the AI Analyst: the user's questions on the right, answers on the left with
/// Markdown formatting and a copy button.
struct AnalystMessageView: View {
    let message: AIChatMessage
    let isStreaming: Bool

    private var isUser: Bool {
        message.role == .user
    }

    var body: some View {
        HStack(alignment: .top) {
            if isUser {
                Spacer(minLength: 80)
            }

            VStack(alignment: .leading, spacing: 6) {
                if message.text.isEmpty, isStreaming {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Thinking…")
                            .foregroundStyle(.secondary)
                            .shimmer()
                    }
                } else {
                    Text(AISummaryCard.markdown(message.text))
                        .textSelection(.enabled)
                }

                if !isUser, !message.text.isEmpty, !isStreaming {
                    Button("Copy", systemImage: "doc.on.doc") {
                        Pasteboard.copy(message.text)
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(isUser ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.quinary), in: .rect(cornerRadius: 14))

            if !isUser {
                Spacer(minLength: 40)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isUser ? Text("You asked") : Text("Answer"))
        .accessibilityValue(Text(message.text))
    }
}
