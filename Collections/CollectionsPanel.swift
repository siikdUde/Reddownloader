import SwiftUI

/// Tag, star, and annotate the job's posts, then filter by tag and export a collection as a
/// folder of files or a CSV. Tags last between launches and are suggested across jobs.
struct CollectionsPanel: View {
    @Environment(DownloadSession.self) private var session

    private enum Filter: Hashable {
        case all
        case untagged
        case starred
        case tag(String)
    }

    @State private var store = PostTagStore()
    @State private var items: [ExportItem] = []
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var selection = Set<String>()
    @State private var newTag = ""
    @State private var noteDraft = ""
    @State private var exported: URL?

    private var job: String { session.jobTitle }

    /// Reddit post IDs are unique; CSV rows can hold several links, so the link is part of the key.
    private static func key(_ item: ExportItem) -> String {
        "\(item.postID)@\(item.url.absoluteString)"
    }

    private func annotation(_ item: ExportItem) -> PostAnnotation {
        store.annotation(job: job, postID: Self.key(item))
    }

    private var jobTags: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in items {
            for tag in annotation(item).tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { (tag: $0.key, count: $0.value) }
    }

    private var shown: [ExportItem] {
        items.filter { item in
            let annotation = annotation(item)
            let matchesFilter = switch filter {
            case .all: true
            case .untagged: annotation.tags.isEmpty
            case .starred: annotation.rating >= 4
            case .tag(let tag): annotation.tags.contains(tag)
            }
            guard matchesFilter else { return false }
            return query.isEmpty || item.title.localizedStandardContains(query) || annotation.note.localizedStandardContains(query)
                || annotation.tags.contains { $0.localizedStandardContains(query) }
        }
    }

    private var selectedItems: [ExportItem] {
        items.filter { selection.contains(Self.key($0)) }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 200)
            Divider()
            grid
                .frame(maxWidth: .infinity)
            if !selection.isEmpty {
                Divider()
                inspector
                    .frame(width: 280)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(Theme.animation, value: selection.isEmpty)
        .searchable(text: $query, prompt: "Search titles, tags, and notes")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    Button("Copy Shown Files to Folder", systemImage: "folder.badge.plus", action: exportFiles)
                    Button("Save Shown as CSV", systemImage: "tablecells", action: exportCSV)
                }
                .disabled(shown.isEmpty)
            }
        }
        .task {
            items = ExportItem.items(from: session).filter { !$0.files.isEmpty }
        }
        .onChange(of: selection) {
            noteDraft = selectedItems.count == 1 ? selectedItems.first.map { annotation($0).note } ?? "" : ""
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List {
            filterRow("All Posts", systemImage: "square.grid.2x2", count: items.count, filter: .all)
            filterRow("Untagged", systemImage: "tag.slash", count: items.count { annotation($0).tags.isEmpty }, filter: .untagged)
            filterRow("Starred", systemImage: "star.fill", count: items.count { annotation($0).rating >= 4 }, filter: .starred)
            Section("Tags") {
                if jobTags.isEmpty {
                    Text("Select posts to add tags.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(jobTags, id: \.tag) { entry in
                    filterRow(LocalizedStringKey(entry.tag), systemImage: "tag", count: entry.count, filter: .tag(entry.tag))
                }
            }
            if let exported {
                Label("Exported \(exported.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
        .listStyle(.sidebar)
    }

    private func filterRow(_ title: LocalizedStringKey, systemImage: String, count: Int, filter: Filter) -> some View {
        Button {
            self.filter = filter
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(self.filter == filter ? Color.accentColor.opacity(0.2) : Color.clear)
    }

    // MARK: - Grid

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(shown, id: \.url) { item in
                    card(item)
                }
            }
            .padding()
        }
        .overlay {
            if shown.isEmpty {
                ContentUnavailableView("No Posts", systemImage: "tag", description: Text("Nothing matches this filter."))
            }
        }
    }

    private func card(_ item: ExportItem) -> some View {
        let annotation = annotation(item)
        let isSelected = selection.contains(Self.key(item))
        return VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let file = item.files.first {
                        LocalThumbnail(file: file, maxPixelSize: 360)
                    }
                }
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .topTrailing) {
                    if annotation.rating > 0 {
                        Text("\(Image(systemName: "star.fill")) \(annotation.rating)")
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !annotation.note.isEmpty {
                        Image(systemName: "note.text")
                            .padding(6)
                            .glassEffect(.regular, in: .circle)
                            .padding(6)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .strokeBorder(.tint, lineWidth: isSelected ? 3 : 0)
                }
            Text(item.title)
                .font(.callout)
                .lineLimit(1)
            if !annotation.tags.isEmpty {
                Text(annotation.tags.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            if isSelected { selection.remove(Self.key(item)) } else { selection.insert(Self.key(item)) }
        }
        .contextMenu {
            Button("Quick Look", systemImage: "eye") {
                if let file = item.files.first {
                    session.preview(file, among: item.files)
                }
            }
            Button("Select Only This") {
                selection = [Self.key(item)]
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Inspector

    private var inspector: some View {
        let chosen = selectedItems
        let shared = chosen.map { Set(annotation($0).tags) }.reduce(chosen.first.map { Set(annotation($0).tags) } ?? []) { $0.intersection($1) }
        let rating = chosen.count == 1 ? chosen.first.map { annotation($0).rating } ?? 0 : 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("\(chosen.count) selected")
                        .font(.headline)
                    Spacer()
                    Button("Done") {
                        selection = []
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Rating")
                        .font(.subheadline.bold())
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { star in
                            Button {
                                store.update(job: job, postIDs: selection) { $0.rating = $0.rating == star ? 0 : star }
                            } label: {
                                Image(systemName: star <= rating ? "star.fill" : "star")
                                    .foregroundStyle(.yellow)
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("\(star) stars"))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Tags")
                        .font(.subheadline.bold())
                    FlowLayout(spacing: 6) {
                        ForEach(shared.sorted(), id: \.self) { tag in
                            Button {
                                store.update(job: job, postIDs: selection) { $0.tags.removeAll { $0 == tag } }
                            } label: {
                                Label(tag, systemImage: "xmark")
                                    .labelStyle(TrailingIconLabelStyle())
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.tint.opacity(0.2), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("Add tag", text: $newTag)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addTag)
                    let suggestions = store.allTags.filter { !shared.contains($0) }.prefix(12)
                    if !suggestions.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(Array(suggestions), id: \.self) { tag in
                                Button("+ \(tag)") {
                                    store.update(job: job, postIDs: selection) { $0.tags.append(tag) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                if chosen.count == 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Notes")
                            .font(.subheadline.bold())
                        TextField("Notes", text: $noteDraft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(4...10)
                        Button("Save Note") {
                            let note = noteDraft
                            store.update(job: job, postIDs: selection) { $0.note = note }
                        }
                        .disabled(noteDraft == chosen.first.map { annotation($0).note })
                    }
                }
            }
            .padding()
        }
    }

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: .whitespaces)
        guard !tag.isEmpty else { return }
        store.update(job: job, postIDs: selection) { $0.tags.append(tag) }
        newTag = ""
    }

    // MARK: - Export

    private var collectionName: String {
        switch filter {
        case .all: "All"
        case .untagged: "Untagged"
        case .starred: "Starred"
        case .tag(let tag): FolderNaming.sanitize(tag)
        }
    }

    private func exportFiles() {
        guard let folder = session.jobFolder?.appending(path: "Collections/\(collectionName)", directoryHint: .isDirectory) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in shown.flatMap(\.files) {
                let destination = folder.appending(path: file.lastPathComponent)
                if !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
                    // Linked where possible, so collections take no extra space.
                    do {
                        try FileManager.default.linkItem(at: file, to: destination)
                    } catch {
                        try FileManager.default.copyItem(at: file, to: destination)
                    }
                }
            }
            exported = folder
            FileRevealer.reveal([folder])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

    private func exportCSV() {
        guard let folder = session.jobFolder else { return }
        func field(_ value: String) -> String {
            value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) ? "\"" + value.replacing("\"", with: "\"\"") + "\"" : value
        }
        var lines = ["post_id,posted_utc,community,title,rating,tags,note,files"]
        for item in shown {
            let annotation = annotation(item)
            lines.append([
                item.postID,
                item.created.map { Date.ISO8601FormatStyle().format($0) } ?? "",
                item.subreddit,
                item.title,
                String(annotation.rating),
                annotation.tags.joined(separator: "; "),
                annotation.note,
                item.files.map(\.lastPathComponent).joined(separator: " ")
            ].map(field).joined(separator: ","))
        }
        let file = folder.appending(path: "Collection - \(collectionName).csv")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            exported = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}

/// Puts the icon after the title, for removable tag chips.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
                .imageScale(.small)
        }
    }
}
