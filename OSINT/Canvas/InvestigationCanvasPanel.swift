import SwiftUI
import UniformTypeIdentifiers

/// A link-analysis board: put accounts, communities, sites, and notes on a canvas, then expand
/// any of them into its connections: the communities an account uses, accounts acting in sync
/// or writing alike, sites they link to, a community's busiest posters. Boards are saved and
/// can be exported as images or data.
struct InvestigationCanvasPanel: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    @State private var store = BoardStore()
    @State private var board = InvestigationBoard(name: String(localized: "Untitled Board"))
    @State private var selected: BoardNode.ID?
    @State private var scale = 1.0
    @State private var offset = CGSize.zero
    @State private var panStart: CGSize?
    @State private var dragStart: [BoardNode.ID: CGPoint] = [:]
    @State private var newKind = BoardNode.Kind.account
    @State private var newValue = ""
    @State private var expanding: BoardExpansion?
    @State private var message: String?

    var body: some View {
        HStack(spacing: 0) {
            canvas
            Divider()
            inspector
                .frame(width: 290)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu("Boards", systemImage: "rectangle.stack") {
                    Button("New Board", systemImage: "plus") { newBoard() }
                    if !store.boards.isEmpty {
                        Divider()
                        ForEach(store.boards.sorted { $0.updated > $1.updated }) { saved in
                            Button(saved.name) { open(saved) }
                        }
                    }
                }
                Button("Arrange", systemImage: "circle.hexagongrid") { arrange() }
                    .disabled(board.nodes.count < 2)
                Button("Fit", systemImage: "arrow.up.left.and.down.right.magnifyingglass") { fit() }
                Menu("Export", systemImage: "square.and.arrow.up") {
                    Button("Image (.png)", action: exportImage)
                    Button("Board Data (.json)", action: exportJSON)
                }
                .disabled(board.nodes.isEmpty)
            }
        }
        .task {
            if let latest = store.boards.max(by: { $0.updated < $1.updated }) {
                board = latest
            } else if let profile = session.profile {
                board.add(.account, profile.username)
                save()
            }
        }
    }

    // MARK: - Canvas

    private func screenPoint(_ node: BoardNode, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + node.x * scale + offset.width, y: size.height / 2 + node.y * scale + offset.height)
    }

    private var canvas: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let positions = Dictionary(uniqueKeysWithValues: board.nodes.map { ($0.id, screenPoint($0, in: size)) })
            ZStack {
                // Dot grid background, which also takes the pan gesture.
                Canvas { context, size in
                    let spacing = 28 * scale
                    guard spacing > 6 else { return }
                    let startX = (offset.width + size.width / 2).truncatingRemainder(dividingBy: spacing)
                    let startY = (offset.height + size.height / 2).truncatingRemainder(dividingBy: spacing)
                    var path = Path()
                    var x = startX
                    while x < size.width {
                        var y = startY
                        while y < size.height {
                            path.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                            y += spacing
                        }
                        x += spacing
                    }
                    context.fill(path, with: .color(.secondary.opacity(0.25)))
                }
                .contentShape(.rect)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            let start = panStart ?? offset
                            panStart = start
                            offset = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
                        }
                        .onEnded { _ in panStart = nil }
                )
                .onTapGesture { selected = nil }

                // Edges, with their labels when zoomed in enough to read.
                Canvas { context, _ in
                    for edge in board.edges {
                        guard let from = positions[edge.from], let to = positions[edge.to] else { continue }
                        var path = Path()
                        path.move(to: from)
                        path.addLine(to: to)
                        let highlighted = selected == edge.from || selected == edge.to
                        context.stroke(path, with: .color(highlighted ? .accentColor : .secondary.opacity(0.5)),
                                       lineWidth: min(1 + log(1 + edge.weight), 5) * (highlighted ? 1.4 : 1))
                        if scale >= 0.75 {
                            let middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
                            context.draw(Text(edge.label).font(.caption2).foregroundStyle(.secondary), at: middle)
                        }
                    }
                }
                .allowsHitTesting(false)

                ForEach(board.nodes) { node in
                    nodeView(node)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                        .position(positions[node.id] ?? .zero)
                        .gesture(nodeDrag(node))
                        .onTapGesture { selected = node.id }
                }

                if board.nodes.isEmpty {
                    ContentUnavailableView("Empty Board", systemImage: "point.3.connected.trianglepath.dotted", description: Text("Add an account, community, or site on the right, then expand it to discover connections."))
                }
            }
            .clipped()
            .gesture(MagnifyGesture().onChanged { value in
                scale = min(max(value.magnification * scale, 0.25), 3)
            })
            .overlay(alignment: .bottomLeading) {
                HStack {
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { scale = max(scale / 1.25, 0.25) }
                    Text(scale, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(width: 48)
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { scale = min(scale * 1.25, 3) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(8)
                .glassEffect(.regular, in: .capsule)
                .padding(12)
            }
        }
        .background(.background)
    }

    private func nodeView(_ node: BoardNode) -> some View {
        let isSelected = selected == node.id
        let degree = board.edges.count { $0.from == node.id || $0.to == node.id }
        return HStack(spacing: 6) {
            Image(systemName: node.kind.systemImage)
                .foregroundStyle(node.kind.color)
            Text(node.label)
                .font(.callout.weight(isSelected ? .bold : .medium))
                .lineLimit(1)
            if degree > 0 {
                Text(degree, format: .number)
                    .font(.caption2.bold())
                    .padding(.horizontal, 5)
                    .background(node.kind.color.opacity(0.25), in: .capsule)
            }
            if node.isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(isSelected ? Color.accentColor : node.kind.color.opacity(0.6), lineWidth: isSelected ? 2.5 : 1.2))
        .shadow(color: .black.opacity(isSelected ? 0.25 : 0.1), radius: isSelected ? 6 : 2, y: 1)
        .scaleEffect(min(max(scale, 0.6), 1.3))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private func nodeDrag(_ node: BoardNode) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                guard let index = board.nodes.firstIndex(where: { $0.id == node.id }) else { return }
                let start = dragStart[node.id] ?? CGPoint(x: board.nodes[index].x, y: board.nodes[index].y)
                dragStart[node.id] = start
                board.nodes[index].x = start.x + value.translation.width / scale
                board.nodes[index].y = start.y + value.translation.height / scale
                selected = node.id
            }
            .onEnded { _ in
                dragStart[node.id] = nil
                save()
            }
    }

    // MARK: - Inspector

    private var inspector: some View {
        Form {
            Section("Board") {
                TextField("Name", text: $board.name)
                    .onSubmit(save)
                LabeledContent("Items", value: "\(board.nodes.count) · \(board.edges.count) links")
                if let profile = session.profile, !board.nodes.contains(where: { $0.id == BoardNode.makeID(.account, profile.username) }) {
                    Button("Add u/\(profile.username)", systemImage: "person.crop.circle.badge.plus") {
                        selected = mutate { $0.add(.account, profile.username) }
                    }
                }
            }
            Section("Add") {
                Picker("Kind", selection: $newKind) {
                    ForEach(BoardNode.Kind.allCases) { Label(String(localized: $0.title), systemImage: $0.systemImage).tag($0) }
                }
                TextField(newKind == .note ? "Note text" : "Name", text: $newValue)
                    .onSubmit(addNode)
                Button("Add to Board", systemImage: "plus.circle.fill", action: addNode)
                    .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let node = board.nodes.first(where: { $0.id == selected }) {
                nodeSection(node)
            }
            if let message {
                Section {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func nodeSection(_ node: BoardNode) -> some View {
        Section(node.label) {
            ForEach(BoardExpansion.available(for: node.kind)) { expansion in
                Button {
                    expand(node, with: expansion)
                } label: {
                    HStack {
                        Label(String(localized: expansion.title), systemImage: expansion.systemImage)
                        Spacer()
                        if expanding == expansion {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(expanding != nil)
            }
            Toggle("Pin in place", isOn: Binding(
                get: { node.isPinned },
                set: { pinned in mutate { board in board.nodes.firstIndex { $0.id == node.id }.map { board.nodes[$0].isPinned = pinned } } }
            ))
            TextField("Notes", text: Binding(
                get: { node.note },
                set: { text in
                    if let index = board.nodes.firstIndex(where: { $0.id == node.id }) { board.nodes[index].note = text }
                }
            ), axis: .vertical)
            .lineLimit(2...6)
            .onSubmit(save)
            if node.kind == .account {
                Button("Open in App", systemImage: "person.crop.circle") {
                    save()
                    session.openProfiles(node.value)
                    dismiss()
                }
            }
            if let url = webURL(for: node) {
                Button("Open in Browser", systemImage: "safari") { openURL(url) }
            }
            Button("Remove from Board", systemImage: "trash", role: .destructive) {
                mutate { $0.remove(node.id) }
                selected = nil
            }
        }
        let links = board.edges.filter { $0.from == node.id || $0.to == node.id }
        if !links.isEmpty {
            Section("Connections (\(links.count))") {
                ForEach(links) { edge in
                    let otherID = edge.from == node.id ? edge.to : edge.from
                    Button {
                        selected = otherID
                    } label: {
                        VStack(alignment: .leading) {
                            Text(board.nodes.first { $0.id == otherID }?.label ?? otherID)
                            Text(edge.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func webURL(for node: BoardNode) -> URL? {
        switch node.kind {
        case .account: URL(string: "https://www.reddit.com/user/\(node.value)/")
        case .community: URL(string: "https://www.reddit.com/r/\(node.value)/")
        case .domain: URL(string: "https://\(node.value)")
        case .note: nil
        }
    }

    // MARK: - Actions

    @discardableResult
    private func mutate<Result>(_ change: (inout InvestigationBoard) -> Result) -> Result {
        let result = change(&board)
        save()
        return result
    }

    private func save() {
        store.save(board)
    }

    private func addNode() {
        let value = newValue.trimmingCharacters(in: .whitespaces).replacing(/^(u\/|r\/|\/u\/|\/r\/|https?:\/\/)/, with: "")
        guard !value.isEmpty else { return }
        let center = (x: -offset.width / scale, y: -offset.height / scale)
        selected = mutate { $0.add(newKind, newKind == .domain ? DomainIntel.registrableDomain(value) : value, near: nil) }
        if let index = board.nodes.firstIndex(where: { $0.id == selected }) {
            board.nodes[index].x = center.x
            board.nodes[index].y = center.y
            if newKind == .note { board.nodes[index].note = value }
        }
        save()
        newValue = ""
    }

    private func expand(_ node: BoardNode, with expansion: BoardExpansion) {
        expanding = expansion
        message = nil
        Task {
            do {
                let findings = try await BoardExpander.expand(node, with: expansion)
                withAnimation(.spring(duration: 0.6, bounce: 0.35)) {
                    mutate { board in
                    for (index, finding) in findings.enumerated() {
                        let id = board.add(finding.kind, finding.value, near: (node.x, node.y), index: index, of: findings.count)
                        board.connect(node.id, id, label: finding.label, weight: finding.weight)
                    }
                    }
                }
                message = findings.isEmpty ? Self.emptyMessage(expansion) : String(localized: "Added \(findings.count) connections.")
            } catch {
                message = error.localizedDescription
            }
            expanding = nil
        }
    }

    private static func emptyMessage(_ expansion: BoardExpansion) -> String {
        switch expansion {
        case .similarWriters, .domains, .linkingAccounts:
            String(localized: "Nothing found. This uses archived comments, so read them in Comment Explorer or Stylometry Lab first.")
        case .communities, .savedMembers:
            String(localized: "Nothing found. Open the account in the app first so it’s saved.")
        default:
            String(localized: "Nothing found.")
        }
    }

    private func newBoard() {
        save()
        board = InvestigationBoard(name: String(localized: "Board \(store.boards.count + 1)"))
        if let profile = session.profile { board.add(.account, profile.username) }
        selected = nil
        offset = .zero
        scale = 1
        save()
    }

    private func open(_ saved: InvestigationBoard) {
        save()
        board = saved
        selected = nil
        fit()
    }

    private func arrange() {
        let snapshot = board
        Task {
            var arranged = snapshot
            arranged = await Task.detached { var copy = arranged; copy.layOut(); return copy }.value
            withAnimation(.spring(duration: 0.6)) {
                board.nodes = arranged.nodes
            }
            save()
            fit()
        }
    }

    private func fit() {
        guard !board.nodes.isEmpty else { return }
        let xs = board.nodes.map(\.x), ys = board.nodes.map(\.y)
        let width = (xs.max()! - xs.min()!) + 260
        let height = (ys.max()! - ys.min()!) + 160
        withAnimation(Theme.animation) {
            scale = min(max(min(700 / width, 520 / height), 0.25), 1.5)
            offset = CGSize(width: -(xs.max()! + xs.min()!) / 2 * scale, height: -(ys.max()! + ys.min()!) / 2 * scale)
        }
    }

    // MARK: - Export

    private func exportFolder() -> URL? {
        session.outputFolder?.appending(path: "Boards", directoryHint: .isDirectory)
    }

    private func exportImage() {
        guard let folder = exportFolder() else { return }
        let renderer = ImageRenderer(content: BoardImage(board: board))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let file = folder.appending(path: "\(FolderNaming.sanitize(board.name)).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try CollageRenderer.write(image, as: .png, to: file)
            message = String(localized: "Saved \(file.lastPathComponent)")
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }

    private func exportJSON() {
        guard let folder = exportFolder() else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let file = folder.appending(path: "\(FolderNaming.sanitize(board.name)).json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try encoder.encode(board).write(to: file, options: .atomic)
            message = String(localized: "Saved \(file.lastPathComponent)")
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}

/// The whole board drawn at full size on white, for exporting as an image.
private struct BoardImage: View {
    let board: InvestigationBoard

    var body: some View {
        let xs = board.nodes.map(\.x), ys = board.nodes.map(\.y)
        let minX = (xs.min() ?? 0) - 160, minY = (ys.min() ?? 0) - 80
        let width = ((xs.max() ?? 0) + 160) - minX
        let height = ((ys.max() ?? 0) + 80) - minY + 40
        let positions = Dictionary(uniqueKeysWithValues: board.nodes.map { ($0.id, CGPoint(x: $0.x - minX, y: $0.y - minY + 40)) })
        ZStack(alignment: .topLeading) {
            Color.white
            Canvas { context, _ in
                for edge in board.edges {
                    guard let from = positions[edge.from], let to = positions[edge.to] else { continue }
                    var path = Path()
                    path.move(to: from)
                    path.addLine(to: to)
                    context.stroke(path, with: .color(.gray.opacity(0.6)), lineWidth: min(1 + log(1 + edge.weight), 5))
                    context.draw(Text(edge.label).font(.caption2).foregroundStyle(.gray), at: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
                }
            }
            ForEach(board.nodes) { node in
                HStack(spacing: 6) {
                    Image(systemName: node.kind.systemImage)
                        .foregroundStyle(node.kind.color)
                    Text(node.label)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.black)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white, in: .capsule)
                .overlay(Capsule().strokeBorder(node.kind.color, lineWidth: 1.5))
                .position(positions[node.id] ?? .zero)
            }
            Text(board.name)
                .font(.headline)
                .foregroundStyle(.black)
                .padding(12)
        }
        .frame(width: max(width, 400), height: max(height, 300))
        .environment(\.colorScheme, .light)
    }
}
