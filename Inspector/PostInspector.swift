import SwiftUI

/// A side panel with everything known about one post: a big preview, where and when it was
/// posted, what became of it, the media links found, the files saved, and quick actions.
/// The arrow buttons, or ⌘↑ and ⌘↓, step through the posts currently shown.
struct PostInspector: View {
    /// The posts currently shown, in order, for stepping between them.
    let links: [PostLink]

    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    /// The inspected post's saved files and their total size, read when the post or its status
    /// changes rather than on every redraw, since listing the folder touches the disk.
    @State private var files: [URL] = []
    @State private var filesSize = ""

    private var link: PostLink? {
        guard let id = session.inspectedLinkID, session.links.indices.contains(id) else { return nil }
        return session.links[id]
    }

    private var position: Int? {
        links.firstIndex { $0.id == session.inspectedLinkID }
    }

    var body: some View {
        Group {
            if let link {
                ScrollView {
                    content(for: link)
                        .padding()
                        .id(link.id)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 12)),
                            removal: .opacity
                        ))
                }
            } else {
                ContentUnavailableView(
                    "No Post Selected",
                    systemImage: "sidebar.trailing",
                    description: Text("Choose Inspect from a post’s menu, or click a post, to see its details here.")
                )
            }
        }
        .animation(Theme.animation, value: session.inspectedLinkID)
        .task(id: filesKey) {
            refreshFiles()
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Previous Post", systemImage: "chevron.up", action: previous)
                    .disabled((position ?? 0) == 0)
                    .keyboardShortcut(.upArrow, modifiers: .command)
                Button("Next Post", systemImage: "chevron.down", action: next)
                    .disabled(position.map { $0 >= links.count - 1 } ?? true)
                    .keyboardShortcut(.downArrow, modifiers: .command)
            }
        }
    }

    @ViewBuilder
    private func content(for link: PostLink) -> some View {
        let post = link.redditPost

        VStack(alignment: .leading, spacing: 16) {
            PostThumbnail(link: link, localFile: files.first)
                .overlay(alignment: .topLeading) {
                    PostBadges(link: link)
                        .padding(8)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(link.displayTitle)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                Text(link.displaySubtitle)
                    .foregroundStyle(.secondary)
                LinkStatusView(status: session.displayStatus(for: link))
                    .font(.callout)
                    .padding(.top, 2)
            }

            actions(for: link, hasFiles: !files.isEmpty)
            AddToCaseMenu(link: link)
                .menuStyle(.button)
                .buttonStyle(.bordered)

            if !files.isEmpty {
                InspectorSection(title: "Saved Files", systemImage: "folder") {
                    SavedFilesStrip(files: files) { file in
                        session.preview(file, among: files)
                    }
                    Text("\(files.count) files · \(filesSize)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            InspectorSection(title: "Details", systemImage: "info.circle") {
                if let post {
                    InspectorRow(title: "Kind", value: post.kind == .comment ? String(localized: "Comment") : String(localized: "Post"))
                    InspectorRow(title: "Status", value: String(localized: post.visibility.title))
                    if !post.subreddit.isEmpty {
                        InspectorRow(title: "Subreddit", value: "r/\(post.subreddit)", copyable: true)
                    }
                    if let created = post.created {
                        InspectorRow(title: "Posted", value: created.formatted(date: .abbreviated, time: .shortened))
                        InspectorRow(title: "Age", value: created.formatted(.relative(presentation: .named)))
                    }
                    InspectorRow(title: "Post ID", value: post.postID, copyable: true)
                } else {
                    InspectorRow(title: "CSV row", value: link.rowNumber.formatted())
                    InspectorRow(title: "Site", value: link.host)
                }
                InspectorRow(title: "File prefix", value: FolderNaming.filePrefix(for: link), copyable: true)
            }

            let mediaURLs = post?.archivedMediaURLs.isEmpty == false ? post?.archivedMediaURLs ?? [] : [link.url]
            InspectorSection(title: "Media Links", systemImage: "link") {
                ForEach(mediaURLs, id: \.self) { url in
                    MediaLinkRow(url: url)
                }
            }

            if let insight = session.smartSearch.insight(for: link.id), !insight.labels.isEmpty || !insight.text.isEmpty {
                InspectorSection(title: "Found in the Images", systemImage: "sparkle.magnifyingglass") {
                    if !insight.labels.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(insight.labels.prefix(12), id: \.self) { label in
                                Text(label)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.tint.opacity(0.15), in: .capsule)
                            }
                        }
                    }
                    if !insight.text.isEmpty {
                        Text(insight.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(6)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func actions(for link: PostLink, hasFiles: Bool) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button("Open", systemImage: "safari") {
                    openURL(link.url)
                }
                .help("Open the post in your browser")
                Button("Wayback", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90") {
                    if let url = URL(string: "https://web.archive.org/web/*/" + link.url.absoluteString) {
                        openURL(url)
                    }
                }
                .help("See saved copies of the post in the Wayback Machine")
                if hasFiles {
                    Button("Preview", systemImage: "eye") {
                        session.preview(link)
                    }
                }
                Button(FileRevealer.linkActionTitle, systemImage: "folder") {
                    session.reveal(link)
                }
                .labelStyle(.iconOnly)
                .disabled(session.jobFolder == nil)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        }
    }

    /// Changes when a different post is inspected or the inspected post finishes downloading.
    private var filesKey: String {
        guard let link else { return "" }
        return "\(link.id)-\(session.displayStatus(for: link))"
    }

    private func refreshFiles() {
        guard let link else {
            files = []
            return
        }
        files = session.savedFiles(for: link)
        let bytes = files.reduce(Int64(0)) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        filesSize = bytes.formatted(.byteCount(style: .file))
    }

    private func previous() {
        guard let position, position > 0 else { return }
        session.inspectedLinkID = links[position - 1].id
    }

    private func next() {
        guard let position, position + 1 < links.count else { return }
        session.inspectedLinkID = links[position + 1].id
    }
}
