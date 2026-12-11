#if os(iOS)
import Photos
import UniformTypeIdentifiers

/// Adds downloaded images and videos to the Photos library. It only asks for add-only access,
/// so the app never sees the user's existing photos.
nonisolated enum PhotoLibrarySaver {
    /// Asks for permission up front, so the prompt appears when the user turns the option on.
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    /// Adds each file in turn, returning how many Photos accepted. Formats Photos can't read,
    /// such as some WebP files, are skipped rather than failing the rest.
    static func add(_ files: [URL]) async -> Int {
        guard !files.isEmpty, await requestAccess() else { return 0 }

        var added = 0
        for file in files {
            let type = UTType(filenameExtension: file.pathExtension)
            let resourceType: PHAssetResourceType = type?.conforms(to: .movie) == true ? .video : .photo
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: resourceType, fileURL: file, options: nil)
                }
                added += 1
            } catch {
                continue
            }
        }
        return added
    }
}
#endif
