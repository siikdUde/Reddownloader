import SwiftUI

/// Finds pictures in the job's folder that are the same image saved more than once, such as
/// reposts across communities or resized copies, and can move the extra copies to the Trash.
struct SimilarImagesPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var prints: [ImageFingerprint] = []
    @State private var progress: (done: Int, total: Int)?
    @State private var threshold = 6.0
    @State private var pendingTrash: SimilarCluster?
    @State private var isConfirmingTrash = false
    @State private var trashAllPending = false
    @State private var scan: Task<Void, Never>?

    private var clusters: [SimilarCluster] {
        SimilarCluster.clusters(from: prints, threshold: Int(threshold))
    }

    var body: some View {
        let clusters = clusters

        VStack(spacing: 0) {
            controls(clusters: clusters)
                .padding()
            Divider()

            if let progress, progress.done < progress.total {
                VStack(spacing: 10) {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .frame(maxWidth: 360)
                    Text("Fingerprinting \(progress.done) of \(progress.total) images…")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if clusters.isEmpty {
                ContentUnavailableView(
                    prints.isEmpty ? "No Images Yet" : "No Look-Alikes",
                    systemImage: "square.on.square",
                    description: Text(prints.isEmpty ? "Download some images first, then look for similar ones." : "No images are this similar. Try a looser match.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: Theme.cardSpacing) {
                        ForEach(clusters) { cluster in
                            SimilarClusterView(cluster: cluster) {
                                pendingTrash = cluster
                                isConfirmingTrash = true
                            }
                        }
                    }
                    .padding()
                }
            }
        }
        .animation(Theme.animation, value: clusters.count)
        .task {
            await runScan()
        }
        .onDisappear {
            scan?.cancel()
        }
        .confirmationDialog("Move \(pendingTrash?.extras.count ?? 0) copies to the Trash?", isPresented: $isConfirmingTrash, presenting: pendingTrash) { cluster in
            Button("Move to Trash", role: .destructive) {
                trash(cluster.extras)
            }
        } message: { _ in
            Text("The largest copy is kept. You can put the others back from the Trash.")
        }
        .confirmationDialog("Move every extra copy to the Trash?", isPresented: $trashAllPending) {
            Button("Move \(clusters.reduce(0) { $0 + $1.extras.count }) Files to Trash", role: .destructive) {
                trash(clusters.flatMap(\.extras))
            }
        } message: {
            Text("The largest copy in each group is kept. You can put the others back from the Trash.")
        }
    }

    private func controls(clusters: [SimilarCluster]) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(clusters.count) groups · \(clusters.reduce(0) { $0 + $1.extras.count }) extra copies")
                    .font(.headline)
                    .contentTransition(.numericText())
                Text("\(clusters.reduce(Int64(0)) { $0 + $1.wastedBytes }.formatted(.byteCount(style: .file))) could be freed · \(prints.count) images checked")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            LabeledContent("Match") {
                Slider(value: $threshold, in: 0...16, step: 1) {
                    Text("Match")
                } minimumValueLabel: {
                    Text("Exact")
                } maximumValueLabel: {
                    Text("Loose")
                }
                .frame(width: 220)
            }
            Button("Trash All Extras", systemImage: "trash", role: .destructive) {
                trashAllPending = true
            }
            .disabled(clusters.isEmpty)
            Button("Scan Again", systemImage: "arrow.clockwise") {
                scan?.cancel()
                scan = Task { await runScan() }
            }
            .labelStyle(.iconOnly)
        }
    }

    private func runScan() async {
        guard let folder = session.jobFolder else { return }
        progress = (0, 1)
        prints = await ImageFingerprint.scan(folder: folder) { done, total in
            await MainActor.run {
                progress = (done, total)
            }
        }
        progress = nil
    }

    private func trash(_ images: [ImageFingerprint]) {
        var trashed = Set<URL>()
        for image in images where (try? FileManager.default.trashItem(at: image.file, resultingItemURL: nil)) != nil {
            trashed.insert(image.file)
        }
        withAnimation(Theme.animation) {
            prints.removeAll { trashed.contains($0.file) }
        }
        if trashed.count < images.count {
            session.errorMessage = String(localized: "\(images.count - trashed.count) files couldn’t be moved to the Trash.")
        }
    }
}
