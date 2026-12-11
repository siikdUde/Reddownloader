import SwiftUI

/// Sends the job's images to reverse image search engines to find where else they appear:
/// the original source, reposts under other accounts, and the same photo on other sites.
/// Choose several images and engines to open them all at once, and log what turns up.
struct ReverseSearchPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var images: [SearchableImage] = []
    @State private var filesByLink: [PostLink.ID: [URL]] = [:]
    @State private var selected = Set<SearchableImage.ID>()
    @State private var engines: Set<ReverseSearchEngine> = [.googleLens, .yandex, .tinEye]
    @State private var searched = Set<SearchableImage.ID>()
    @State private var query = ""
    @State private var isConfirmingBatch = false

    /// Opening more tabs than this at once is almost always a mistake.
    private static let batchWarningCount = 12

    private var shown: [SearchableImage] {
        query.isEmpty ? images : images.filter { $0.title.localizedStandardContains(query) || ($0.subreddit ?? "").localizedStandardContains(query) }
    }

    private var tabCount: Int {
        selected.count * engines.count
    }

    var body: some View {
        VStack(spacing: 0) {
            enginesBar
            Divider()
            if images.isEmpty {
                ContentUnavailableView("No Searchable Images", systemImage: "magnifyingglass", description: Text("Reverse search needs images with a public address, such as i.redd.it or Imgur links."))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.gridCardWidth), spacing: 12)], spacing: 12) {
                        ForEach(shown) { image in
                            tile(image)
                        }
                    }
                    .padding()
                }
            }
        }
        .searchable(text: $query, prompt: "Filter by title or subreddit")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(selected.count == shown.count ? "Select None" : "Select All") {
                    selected = selected.count == shown.count ? [] : Set(shown.map(\.id))
                }
                .disabled(shown.isEmpty)
                Button("Search \(selected.count) Selected", systemImage: "magnifyingglass") {
                    if tabCount > Self.batchWarningCount {
                        isConfirmingBatch = true
                    } else {
                        searchSelected()
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(selected.isEmpty || engines.isEmpty)
            }
        }
        .confirmationDialog("Open \(tabCount) browser tabs?", isPresented: $isConfirmingBatch) {
            Button("Open \(tabCount) Tabs", action: searchSelected)
        } message: {
            Text("Each selected image opens once per chosen engine.")
        }
        .task {
            images = SearchableImage.all(from: session.links)
            filesByLink = session.savedFilesByLink()
        }
    }

    private var enginesBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Text("Engines")
                    .foregroundStyle(.secondary)
                ForEach(ReverseSearchEngine.allCases) { engine in
                    Toggle(isOn: Binding(
                        get: { engines.contains(engine) },
                        set: { isOn in
                            if isOn { engines.insert(engine) } else { engines.remove(engine) }
                        }
                    )) {
                        Text(engine.title)
                    }
                    .toggleStyle(.button)
                    .help(Text(engine.strength))
                }
                Spacer()
                Text("\(searched.count) of \(images.count) searched")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
    }

    private func tile(_ image: SearchableImage) -> some View {
        let isSelected = selected.contains(image.id)
        return VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let file = filesByLink[image.linkID]?.first {
                        LocalThumbnail(file: file, maxPixelSize: 400)
                    } else {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                    }
                }
                .background(.quinary)
                .clipShape(.rect(cornerRadius: Theme.cardRadius))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                        .shadow(radius: 2)
                        .padding(8)
                }
                .overlay(alignment: .topLeading) {
                    if searched.contains(image.id) {
                        Label("Searched", systemImage: "checkmark")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: .capsule)
                            .padding(8)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .strokeBorder(.tint, lineWidth: isSelected ? 3 : 0)
                }
            Text(image.title)
                .font(.callout)
                .lineLimit(1)
            HStack(spacing: 4) {
                ForEach(ReverseSearchEngine.allCases) { engine in
                    Button(String(engine.title.prefix(1))) {
                        search(image, with: [engine])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Search \(engine.title)")
                }
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            if isSelected { selected.remove(image.id) } else { selected.insert(image.id) }
        }
        .contextMenu {
            ForEach(ReverseSearchEngine.allCases) { engine in
                Button("Search \(engine.title)") {
                    search(image, with: [engine])
                }
            }
            Divider()
            Button("Copy Image Address", systemImage: "link") {
                Pasteboard.copy(image.imageURL.absoluteString)
            }
            Button("Open Image", systemImage: "safari") {
                openURL(image.imageURL)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func search(_ image: SearchableImage, with engines: [ReverseSearchEngine]) {
        for engine in engines {
            if let url = engine.searchURL(for: image.imageURL) {
                openURL(url)
            }
        }
        searched.insert(image.id)
    }

    private func searchSelected() {
        let chosen = ReverseSearchEngine.allCases.filter(engines.contains)
        for image in images where selected.contains(image.id) {
            search(image, with: chosen)
        }
        selected.removeAll()
    }
}
