import SwiftUI

/// Posts pinned to a case, each with a note, newest first.
struct CaseEvidenceView: View {
    @Binding var evidence: [EvidenceItem]

    @Environment(\.openURL) private var openURL

    var body: some View {
        if evidence.isEmpty {
            ContentUnavailableView("Nothing Pinned", systemImage: "pin", description: Text("Pin posts from the Post Inspector or a post’s menu with Add to Case."))
        } else {
            List {
                ForEach($evidence) { $item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: "pin.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title.isEmpty ? String(localized: "Untitled") : item.title)
                                    .bold()
                                Text("u/\(item.username) · r/\(item.subreddit) · \(item.created.map(IntelFormat.day) ?? "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let visibility = PostVisibility(rawValue: item.visibility), visibility != .visible {
                                VisibilityBadge(visibility: visibility)
                            }
                            Button("Open", systemImage: "safari") {
                                openURL(item.url)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                        TextField("Add a note", text: $item.note, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    evidence.remove(atOffsets: offsets)
                }
            }
            .listStyle(.inset)
        }
    }
}
