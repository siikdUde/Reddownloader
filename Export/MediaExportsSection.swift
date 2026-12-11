import SwiftUI

/// The Export Center's rich exports: an MP4 slideshow of the downloaded images with moving
/// pictures and captions, and a printable PDF dossier of the profile.
struct MediaExportsSection: View {
    @Environment(DownloadSession.self) private var session
    @Environment(\.openURL) private var openURL

    @State private var secondsPerSlide = 3.5
    @State private var showsCaptions = true
    @State private var slideshowProgress: Double?
    @State private var slideshowFile: URL?
    @State private var isMakingDossier = false
    @State private var dossierFile: URL?
    @State private var render: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.cardSpacing) {
            slideshowCard
            if session.profile != nil {
                dossierCard
            }
        }
        .animation(Theme.animation, value: slideshowProgress != nil)
        .animation(Theme.animation, value: slideshowFile)
        .animation(Theme.animation, value: dossierFile)
    }

    private var slideshowCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Slideshow Video")
                        .bold()
                    Text("An HD MP4 of the downloaded pictures, each slowly zooming and drifting, cross-fading into the next, with optional captions.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "film.stack")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 36)
            }

            HStack(spacing: 16) {
                Picker("Each picture", selection: $secondsPerSlide) {
                    Text("2 s").tag(2.0)
                    Text("3.5 s").tag(3.5)
                    Text("5 s").tag(5.0)
                    Text("8 s").tag(8.0)
                }
                .fixedSize()
                Toggle("Captions", isOn: $showsCaptions)
                Spacer()
                if let slideshowProgress {
                    ProgressView(value: slideshowProgress)
                        .frame(width: 160)
                    Text(IntelFormat.percent(slideshowProgress))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Button("Cancel", systemImage: "xmark.circle.fill") {
                        render?.cancel()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                } else {
                    Button("Render Video", systemImage: "play.rectangle.on.rectangle", action: renderSlideshow)
                        .buttonStyle(.glassProminent)
                }
            }

            if let slideshowFile {
                resultRow(slideshowFile)
            }
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private var dossierCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PDF Dossier")
                            .bold()
                        Text("A printable report: key findings, activity and rhythm charts, the account’s history and takedowns, and contact sheets of the pictures.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "doc.richtext")
                        .font(.title2)
                        .foregroundStyle(.tint)
                        .frame(width: 36)
                }
                Spacer()
                if isMakingDossier {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Create PDF", systemImage: "doc.badge.plus", action: makeDossier)
                        .buttonStyle(.glassProminent)
                }
            }
            if let dossierFile {
                resultRow(dossierFile)
            }
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
    }

    private func resultRow(_ file: URL) -> some View {
        HStack {
            Label(file.lastPathComponent, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Spacer()
            Button("Open", systemImage: "arrow.up.forward.square") {
                openURL(file)
            }
            Button(FileRevealer.actionTitle, systemImage: "folder") {
                FileRevealer.reveal([file])
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func renderSlideshow() {
        guard let folder = session.jobFolder else { return }
        let slides = ExportItem.items(from: session).flatMap { item in
            item.files.map { file in
                SlideshowRenderer.Slide(
                    file: file,
                    title: item.title,
                    detail: ["r/\(item.subreddit)", item.created.map(IntelFormat.day) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                )
            }
        }
        var settings = SlideshowRenderer.Settings()
        settings.secondsPerSlide = secondsPerSlide
        settings.showsCaptions = showsCaptions
        let output = folder.appending(path: "\(FolderNaming.sanitize(session.jobTitle))-slideshow.mp4")
        slideshowProgress = 0
        slideshowFile = nil

        render = Task {
            do {
                try await SlideshowRenderer.render(slides, settings: settings, to: output) { fraction in
                    await MainActor.run { slideshowProgress = fraction }
                }
                slideshowFile = output
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: output)
            } catch {
                session.errorMessage = error.localizedDescription
            }
            slideshowProgress = nil
        }
    }

    private func makeDossier() {
        guard let profile = session.profile, let folder = session.jobFolder else { return }
        let files = ExportItem.items(from: session).flatMap(\.files)
        let output = folder.appending(path: "\(FolderNaming.sanitize(profile.username))-dossier.pdf")
        isMakingDossier = true
        Task {
            do {
                try await DossierPDFRenderer.render(profile: profile, files: files, to: output)
                dossierFile = output
            } catch {
                session.errorMessage = error.localizedDescription
            }
            isMakingDossier = false
        }
    }
}
