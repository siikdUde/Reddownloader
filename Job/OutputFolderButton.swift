import SwiftUI
import UniformTypeIdentifiers

/// Shows where files are saved, and lets the user pick another folder. On iOS, files go into
/// the app's own folder in the Files app unless the user picks somewhere else.
struct OutputFolderButton: View {
    @Environment(DownloadSession.self) private var session
    @State private var isChoosing = false

    var body: some View {
        Group {
            #if os(iOS)
            Menu {
                Button(FileRevealer.actionTitle, systemImage: "folder", action: session.revealJobFolder)
                    .disabled(session.jobFolder == nil)
                // The folder can't change mid-download, but it can still be opened.
                Group {
                    Button("Choose Another Folder…", systemImage: "folder.badge.plus", action: choose)
                    if !session.usesAppFolder {
                        Button("Use App Folder", systemImage: "arrow.uturn.backward", action: session.useAppFolder)
                    }
                }
                .disabled(session.isRunning)
            } label: {
                FolderLabel()
            }
            #else
            Button(action: choose) {
                FolderLabel()
            }
            .help(session.outputFolder.map { String(localized: "Saving into \($0.path(percentEncoded: false))") } ?? String(localized: "Choose where to save files"))
            .disabled(session.isRunning)
            #endif
        }
        .buttonStyle(.glass)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder], onCompletion: folderChosen)
    }

    private func choose() {
        isChoosing = true
    }

    private func folderChosen(_ result: Result<URL, any Error>) {
        if case .success(let url) = result {
            session.setOutputFolder(url)
        }
    }
}
