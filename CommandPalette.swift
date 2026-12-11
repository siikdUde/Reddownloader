import SwiftUI

/// A searchable list of everything the app can do. Type to filter, use the arrow keys to move,
/// and press Return to run the highlighted command.
struct CommandPalette: View {
    let commands: [PaletteCommand]

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var highlighted: PaletteCommand.ID?
    @FocusState private var isSearchFocused: Bool

    private var matches: [PaletteCommand] {
        commands.filter { $0.isEnabled && $0.matches(query) }.sorted { $0.group < $1.group }
    }

    var body: some View {
        let matches = matches

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .foregroundStyle(.tint)
                    .symbolEffect(.bounce, value: query.isEmpty)
                TextField("Search commands", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isSearchFocused)
                    .onSubmit { run(highlightedCommand(in: matches)) }
            }
            .padding(16)

            Divider()

            ScrollViewReader { proxy in
                List(selection: $highlighted) {
                    ForEach(Dictionary(grouping: matches, by: \.group).keys.sorted(), id: \.self) { group in
                        Section(String(localized: group.title)) {
                            ForEach(matches.filter { $0.group == group }) { command in
                                row(for: command)
                                    .tag(command.id)
                                    .id(command.id)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .onChange(of: highlighted) { _, id in
                    if let id {
                        proxy.scrollTo(id)
                    }
                }
            }
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 480)
        .onAppear {
            isSearchFocused = true
            highlighted = matches.first?.id
        }
        .onChange(of: query) {
            highlighted = self.matches.first?.id
        }
        .onKeyPress(.downArrow) {
            move(by: 1, in: matches)
            return .handled
        }
        .onKeyPress(.upArrow) {
            move(by: -1, in: matches)
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private func row(for command: PaletteCommand) -> some View {
        Button {
            run(command)
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(command.title)
                    if !command.subtitle.isEmpty {
                        Text(command.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: command.systemImage)
                    .foregroundStyle(.tint)
            }
            .padding(.vertical, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func highlightedCommand(in matches: [PaletteCommand]) -> PaletteCommand? {
        matches.first { $0.id == highlighted } ?? matches.first
    }

    private func move(by offset: Int, in matches: [PaletteCommand]) {
        guard !matches.isEmpty else { return }
        let index = matches.firstIndex { $0.id == highlighted } ?? -offset
        let next = min(max(index + offset, 0), matches.count - 1)
        highlighted = matches[next].id
    }

    private func run(_ command: PaletteCommand?) {
        guard let command else { return }
        dismiss()
        // Runs after the palette closes, so commands that open sheets aren't blocked by it.
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            command.action()
        }
    }
}
