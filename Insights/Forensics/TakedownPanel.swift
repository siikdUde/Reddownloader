import Charts
import SwiftUI

/// Every post that's no longer on the profile, with its title as the archive kept it: when they
/// were made, filtered by what happened to them, searchable, and one click from the inspector.
struct TakedownPanel: View {
    let forensics: ProfileForensics
    /// Shows a post in the inspector.
    let inspect: (PostLink.ID) -> Void

    @State private var kind: PostVisibility?
    @State private var query = ""
    @State private var showsAll = false

    private static let previewCount = 12

    private var matches: [ProfileForensics.TakenDownPost] {
        forensics.takenDown.filter { post in
            (kind == nil || post.visibility == kind)
                && (query.isEmpty || post.title.localizedStandardContains(query) || post.subreddit.localizedStandardContains(query))
        }
    }

    var body: some View {
        let matches = matches

        VStack(alignment: .leading, spacing: 14) {
            Chart(forensics.takedownsByMonth) { item in
                BarMark(x: .value("Month", item.month, unit: .month), y: .value("Posts", item.count))
                    .foregroundStyle(by: .value("What happened", String(localized: item.visibility.title)))
                    .opacity(kind == nil || kind == item.visibility ? 1 : 0.25)
            }
            .chartForegroundStyleScale(domain: VisibilityPalette.names, range: VisibilityPalette.colors)
            .chartLegend(.hidden)
            .frame(height: 120)

            HStack {
                Picker("Show", selection: $kind) {
                    Text("All").tag(PostVisibility?.none)
                    ForEach([PostVisibility.deleted, .removed, .hidden], id: \.self) { visibility in
                        Text(visibility.title).tag(PostVisibility?.some(visibility))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                TextField("Search titles", text: $query)
                    .textFieldStyle(.roundedBorder)
            }

            if matches.isEmpty {
                Text("No posts match.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
            } else {
                VStack(spacing: 2) {
                    ForEach(showsAll ? matches : Array(matches.prefix(Self.previewCount))) { post in
                        row(for: post)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                if matches.count > Self.previewCount {
                    Button(showsAll ? "Show Fewer" : "Show All \(matches.count)", systemImage: showsAll ? "chevron.up" : "chevron.down") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .animation(Theme.animation, value: kind)
        .animation(Theme.animation, value: showsAll)
        .animation(Theme.animation, value: query)
    }

    private func row(for post: ProfileForensics.TakenDownPost) -> some View {
        Button {
            inspect(post.linkID)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol(for: post.visibility))
                    .foregroundStyle(VisibilityPalette.color(for: post.visibility))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(post.title.isEmpty ? String(localized: "Untitled") : post.title)
                        .lineLimit(1)
                    Text(post.subreddit.isEmpty ? "" : "r/\(post.subreddit)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let created = post.created {
                    Text(created, format: .dateTime.year().month(.abbreviated).day())
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "sidebar.trailing")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(.rect)
        }
        .buttonStyle(HoverRowButtonStyle())
        .help("Show this post in the inspector")
        .accessibilityLabel("\(post.title), \(String(localized: post.visibility.title)), r/\(post.subreddit)")
    }

    private func symbol(for visibility: PostVisibility) -> String {
        switch visibility {
        case .visible: "eye"
        case .hidden: "eye.slash"
        case .removed: "shield.slash"
        case .deleted: "trash"
        }
    }
}

#Preview {
    TakedownPanel(forensics: ProfileForensics(profile: .sample)) { _ in }
        .padding()
        .frame(width: 640, height: 700)
}
