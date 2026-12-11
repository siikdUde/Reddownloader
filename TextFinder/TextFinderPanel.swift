import SwiftUI

/// Reads the text in every saved image (memes, screenshots, captions, watermarks) and makes it
/// searchable. Pulls out links, email addresses, phone numbers, and usernames, which often
/// connect an account to its other profiles.
struct TextFinderPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    private enum Mode: String, CaseIterable, Identifiable {
        case text
        case details

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .text: "Image Text"
            case .details: "Found Details"
            }
        }
    }

    @State private var texts: [ImageText] = []
    @State private var details: [FoundDetail] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var mode = Mode.details
    @State private var query = ""
    @State private var saved: URL?

    private var matchingTexts: [ImageText] {
        query.isEmpty ? texts : texts.filter { $0.fullText.localizedStandardContains(query) || ($0.postTitle ?? "").localizedStandardContains(query) }
    }

    private var matchingDetails: [FoundDetail] {
        query.isEmpty ? details : details.filter { $0.value.localizedStandardContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let progress {
                VStack(spacing: 6) {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    Text("Reading text in images… \(progress.done) of \(progress.total)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            Picker("Show", selection: $mode) {
                ForEach(Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal)
            .padding(.top, 8)

            switch mode {
            case .text: textList
            case .details: detailsList
            }
        }
        .searchable(text: $query, prompt: "Search text in images")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Save", systemImage: "square.and.arrow.down") {
                    Button("All Text (.txt)") { save(TextScan.textReport(texts), as: "Image Text.txt") }
                    Button("Found Details (.csv)") { save(TextScan.detailsCSV(details), as: "Found Details.csv") }
                }
                .disabled(texts.isEmpty)
            }
        }
        .task {
            await scan()
        }
    }

    @ViewBuilder
    private var textList: some View {
        if texts.isEmpty, progress == nil {
            ContentUnavailableView("No Text Found", systemImage: "text.viewfinder", description: Text("None of the saved images contain readable text."))
        } else {
            List(matchingTexts) { text in
                Button {
                    session.preview(text.file, among: matchingTexts.map(\.file))
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        LocalThumbnail(file: text.file, maxPixelSize: 200)
                            .frame(width: 72, height: 72)
                            .clipShape(.rect(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(text.postTitle ?? text.file.lastPathComponent)
                                .bold()
                                .lineLimit(1)
                            Text(highlighted(text.lines.prefix(6).joined(separator: "\n")))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(6)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Copy Text", systemImage: "doc.on.doc") {
                        Pasteboard.copy(text.fullText)
                    }
                    Button(FileRevealer.actionTitle, systemImage: "folder") {
                        FileRevealer.reveal([text.file])
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var detailsList: some View {
        if details.isEmpty, progress == nil {
            ContentUnavailableView("Nothing Found", systemImage: "person.text.rectangle", description: Text("No links, email addresses, phone numbers, or usernames appear in the images."))
        } else {
            List {
                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                ForEach(FoundDetail.Kind.allCases) { kind in
                    let found = matchingDetails.filter { $0.kind == kind }
                    if !found.isEmpty {
                        Section {
                            ForEach(found) { detail in
                                detailRow(detail)
                            }
                        } header: {
                            Label("\(String(localized: kind.title)) (\(found.count))", systemImage: kind.systemImage)
                        }
                    }
                }
            }
        }
    }

    private func detailRow(_ detail: FoundDetail) -> some View {
        HStack(spacing: 10) {
            Text(detail.value)
                .textSelection(.enabled)
                .lineLimit(1)
            Spacer()
            HStack(spacing: -10) {
                ForEach(detail.files.prefix(4), id: \.self) { file in
                    LocalThumbnail(file: file, maxPixelSize: 100)
                        .frame(width: 28, height: 28)
                        .clipShape(.circle)
                        .overlay(Circle().stroke(.background, lineWidth: 2))
                }
            }
            Text("\(detail.files.count) images")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button("Copy", systemImage: "doc.on.doc") {
                Pasteboard.copy(detail.value)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            if let url = detail.url {
                Button("Open", systemImage: "arrow.up.right.square") {
                    openURL(url)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
        .contextMenu {
            Button("Show Images", systemImage: "eye") {
                if let first = detail.files.first {
                    session.preview(first, among: detail.files)
                }
            }
        }
    }

    /// The text with the search term in bold, colored with the accent color.
    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard !query.isEmpty else { return attributed }
        var searchStart = attributed.startIndex
        while let range = attributed[searchStart...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            attributed[range].foregroundColor = .accentColor
            attributed[range].inlinePresentationIntent = .stronglyEmphasized
            searchStart = range.upperBound
        }
        return attributed
    }

    private func scan() async {
        guard let folder = session.jobFolder else { return }
        let items = ExportItem.items(from: session)
        progress = (0, 0)
        let found = await TextScan.scan(items, in: folder) { done, total in
            await MainActor.run {
                progress = (done, total)
            }
        }
        texts = found
        details = TextScan.details(in: found)
        progress = nil
    }

    private func save(_ contents: String, as name: String) {
        guard let folder = session.jobFolder else { return }
        let file = folder.appending(path: name)
        do {
            try contents.write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
