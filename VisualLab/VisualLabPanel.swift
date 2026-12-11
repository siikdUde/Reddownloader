import SwiftUI

/// A visual explorer for the job's images, all analyzed on device: filter by color, by what's in
/// the picture, or by whether people appear, and pick any image to find others that look like it.
struct VisualLabPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var records: [VisualRecord] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var query = ""
    @State private var families: Set<ColorFamily> = []
    @State private var peopleOnly = false
    @State private var sort = VisualLabSort.newest
    @State private var selected: VisualRecord.ID?
    /// The image whose look-alikes are being shown, if any.
    @State private var anchor: VisualRecord?

    /// The images that pass the filters, ordered by likeness to the anchor or by the chosen sort,
    /// with each one's distance from the anchor.
    private var shown: [(record: VisualRecord, distance: Double?)] {
        let filtered = records.filter { record in
            (families.isEmpty || !record.families.isDisjoint(with: families))
                && (!peopleOnly || record.faceCount > 0)
                && (query.isEmpty || record.labels.contains { $0.localizedStandardContains(query) })
        }
        if let anchor {
            return filtered
                .compactMap { record in record.distance(to: anchor).map { (record, Optional($0)) } }
                .sorted { ($0.1 ?? 0) < ($1.1 ?? 0) }
        }
        return sort.sorted(filtered).map { ($0, nil) }
    }

    var body: some View {
        let shown = shown

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                filterBar
                Divider()
                if let progress, progress.done < progress.total {
                    analyzing(progress)
                } else if shown.isEmpty {
                    ContentUnavailableView(records.isEmpty ? "No Images" : "Nothing Matches", systemImage: "camera.filters",
                                           description: Text(records.isEmpty ? "Download images for this job first." : "Try fewer filters."))
                } else {
                    grid(shown)
                }
            }

            if let record = records.first(where: { $0.id == selected }) {
                Divider()
                VisualDetailSidebar(record: record, isAnchor: anchor?.id == record.id) {
                    withAnimation(Theme.animation) {
                        anchor = anchor?.id == record.id ? nil : record
                    }
                }
                .frame(width: 300)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.animation, value: selected)
        .task {
            guard let folder = session.jobFolder else { return }
            progress = (0, 1)
            let analyzed = await VisualRecord.analyzeFolder(folder) { done, total in
                await MainActor.run { progress = (done, total) }
            }
            withAnimation(Theme.animation) {
                records = analyzed
                progress = nil
            }
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                TextField("Search what’s in the pictures, e.g. dog, beach, car", text: $query)
                    .textFieldStyle(.roundedBorder)
                Toggle("Has people", systemImage: "person.2.fill", isOn: $peopleOnly)
                    .toggleStyle(.button)
                Picker("Sort", selection: $sort) {
                    ForEach(VisualLabSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .fixedSize()
                .disabled(anchor != nil)
            }
            HStack(spacing: 6) {
                ForEach(ColorFamily.allCases) { family in
                    ColorSwatchButton(family: family, isOn: families.contains(family)) {
                        if families.contains(family) {
                            families.remove(family)
                        } else {
                            families.insert(family)
                        }
                    }
                }
                Spacer()
                if let anchor {
                    Button("Clear Look-Alikes", systemImage: "xmark.circle.fill") {
                        withAnimation(Theme.animation) {
                            self.anchor = nil
                        }
                    }
                    .buttonStyle(.borderless)
                    .help("Showing images most like \(anchor.file.lastPathComponent)")
                }
                if !records.isEmpty {
                    Text("\(shown.count) of \(records.count)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
        }
        .padding()
        .animation(Theme.animation, value: families)
    }

    private func analyzing(_ progress: (done: Int, total: Int)) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.filters")
                .font(.largeTitle)
                .foregroundStyle(.tint)
                .symbolEffect(.variableColor.iterative, options: .repeating)
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                .frame(maxWidth: 360)
            Text("Studying \(progress.done) of \(progress.total) images: fingerprints, colors, objects, and faces…")
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func grid(_ shown: [(record: VisualRecord, distance: Double?)]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(shown, id: \.record.id) { item in
                    VisualLabTile(record: item.record, distance: item.distance, isSelected: selected == item.record.id, isAnchor: anchor?.id == item.record.id) {
                        selected = item.record.id
                    }
                }
            }
            .padding()
            .animation(.spring(duration: 0.45, bounce: 0.15), value: anchor?.id)
        }
    }
}
