import CryptoKit
import Foundation

/// Writes a SHA-256 fingerprint of every file in a job's folder, so anyone can later check that
/// the downloaded files haven't been changed. Files are read in chunks, so large videos don't
/// have to fit in memory.
nonisolated enum EvidenceHasher {
    private static let chunkSize = 1 << 20

    static func fileName(for folder: URL) -> String {
        "\(folder.lastPathComponent)-sha256.csv"
    }

    /// Hashes every file in `folder`, except earlier hash lists, and writes the list as a CSV.
    @concurrent
    static func write(for folder: URL) async throws -> URL {
        let output = folder.appending(path: fileName(for: folder))
        let files = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        .filter { !$0.lastPathComponent.hasSuffix("-sha256.csv") }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var lines = ["file,bytes,sha256"]
        for file in files {
            try Task.checkCancellation()
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let digest = try sha256(of: file)
            lines.append("\(csvField(file.lastPathComponent)),\(size),\(digest)")
        }

        try (lines.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
        return output
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { byte in
            let hex = String(byte, radix: 16)
            return byte < 16 ? "0" + hex : hex
        }.joined()
    }

    /// Quotes a value if it contains a comma, quote, or line break.
    private static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"" + value.replacing("\"", with: "\"\"") + "\""
    }
}
