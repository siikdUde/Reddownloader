import SwiftUI

/// The words that come up most in the user's titles, bigger the more often they're used.
/// Select a word to see how many titles use it.
struct KeywordCloud: View {
    let keywords: [ProfileIntel.Keyword]

    @State private var selectedWord: String?
    @State private var visibleCount = 0

    private var maxCount: Int {
        max(keywords.first?.count ?? 1, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 6) {
                ForEach(keywords.prefix(visibleCount).enumerated(), id: \.element.id) { _, keyword in
                    chip(for: keyword)
                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                }
            }

            if let selectedWord, let keyword = keywords.first(where: { $0.word == selectedWord }) {
                Text("“\(keyword.word)” appears in \(keyword.count) titles")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: selectedWord)
        .task {
            // Words pop in one after another, most used first.
            for count in 1...max(keywords.count, 1) {
                withAnimation(.spring(duration: 0.4, bounce: 0.4)) {
                    visibleCount = count
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    private func chip(for keyword: ProfileIntel.Keyword) -> some View {
        let weight = Double(keyword.count) / Double(maxCount)
        let isSelected = keyword.word == selectedWord

        return Button {
            selectedWord = isSelected ? nil : keyword.word
        } label: {
            Text(keyword.word)
                .font(font(for: weight))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Theme.redditTint.opacity(isSelected ? 0.35 : 0.06 + 0.2 * weight), in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(Theme.redditTint.opacity(isSelected ? 0.9 : 0), lineWidth: 1.5)
                }
                .scaleEffect(isSelected ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityValue("\(keyword.count) titles")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Text styles rather than point sizes, so the cloud still follows Dynamic Type.
    private func font(for weight: Double) -> Font {
        switch weight {
        case 0.75...: .title3.bold()
        case 0.5...: .headline
        case 0.25...: .subheadline.weight(.medium)
        default: .caption
        }
    }
}
