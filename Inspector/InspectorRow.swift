import SwiftUI

/// A name and value in the Post Inspector, with an optional button to copy the value.
struct InspectorRow: View {
    let title: LocalizedStringKey
    let value: String
    var copyable = false

    @State private var didCopy = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
                .lineLimit(3)
            if copyable {
                Button(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc", action: copy)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .contentTransition(.symbolEffect(.replace))
                    .help("Copy \(value)")
            }
        }
        .font(.callout)
        .task(id: didCopy) {
            guard didCopy else { return }
            try? await Task.sleep(for: .seconds(1.5))
            didCopy = false
        }
    }

    private func copy() {
        Pasteboard.copy(value)
        didCopy = true
    }
}
