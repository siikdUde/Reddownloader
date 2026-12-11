import Foundation

/// Who prepared an evidence package and why.
nonisolated struct CustodyInfo: Codable, Sendable {
    var examiner: String
    var caseNumber: String
    var notes: String
}

/// A sealed record of a job's files: every file's SHA-256, who packaged it and when, and
/// optionally a ZIP of the whole folder. Packages sit beside the job folders, in "Evidence
/// Packages", so they never end up inside what they describe.
nonisolated struct EvidenceManifest: Codable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        let path: String
        let bytes: Int64
        let sha256: String
        let modified: Date?
    }

    var format = 1
    let created: Date
    let source: String
    let sourceFolder: String
    let custody: CustodyInfo
    let app: String
    let system: String
    let files: [Entry]
    var archive: Entry?

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.bytes }
    }
}

/// The result of checking a folder against an earlier manifest.
nonisolated struct EvidenceVerification: Sendable {
    let checked: Date
    let intact: Int
    let modified: [String]
    let missing: [String]
    let added: [String]

    var isIntact: Bool {
        modified.isEmpty && missing.isEmpty
    }
}

/// A package found on disk.
nonisolated struct EvidencePackage: Identifiable, Sendable {
    let folder: URL
    let manifest: EvidenceManifest
    var id: URL { folder }
}

nonisolated enum EvidencePackager {
    static let packagesFolderName = "Evidence Packages"
    private static let manifestName = "manifest.json"

    static func packagesFolder(for jobFolder: URL) -> URL {
        jobFolder.deletingLastPathComponent().appending(path: packagesFolderName, directoryHint: .isDirectory)
    }

    /// Every file under `folder`, with paths relative to it. Hidden files are skipped.
    static func files(in folder: URL) -> [(url: URL, path: String)] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        let base = folder.standardizedFileURL.path(percentEncoded: false)
        var found: [(URL, String)] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: Set(keys)).isRegularFile) == true else { continue }
            var path = url.standardizedFileURL.path(percentEncoded: false)
            if path.hasPrefix(base) {
                path.removeFirst(base.count)
            }
            found.append((url, path.trimmingPrefix("/").description))
        }
        return found.sorted { $0.1 < $1.1 }
    }

    // MARK: - Building

    @concurrent
    static func build(
        jobFolder: URL,
        source: String,
        custody: CustodyInfo,
        includesArchive: Bool,
        progress: @escaping @Sendable (String, Int, Int) async -> Void
    ) async throws -> EvidencePackage {
        let entries = files(in: jobFolder)
        var hashed: [EvidenceManifest.Entry] = []
        for (offset, entry) in entries.enumerated() {
            try Task.checkCancellation()
            hashed.append(try self.entry(for: entry.url, path: entry.path))
            await progress(String(localized: "Fingerprinting files"), offset + 1, entries.count)
        }

        let created = Date.now
        let stamp = created.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.omitted).dateTimeSeparator(.standard))
        let packageFolder = packagesFolder(for: jobFolder).appending(path: "\(jobFolder.lastPathComponent) \(stamp)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: packageFolder, withIntermediateDirectories: true)

        var manifest = EvidenceManifest(
            created: created,
            source: source,
            sourceFolder: jobFolder.lastPathComponent,
            custody: custody,
            app: appVersion,
            system: ProcessInfo.processInfo.operatingSystemVersionString,
            files: hashed
        )

        if includesArchive {
            await progress(String(localized: "Compressing folder"), 0, 1)
            let archive = packageFolder.appending(path: "\(jobFolder.lastPathComponent).zip")
            try zip(jobFolder, to: archive)
            await progress(String(localized: "Fingerprinting archive"), 1, 1)
            manifest.archive = try entry(for: archive, path: archive.lastPathComponent)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: packageFolder.appending(path: manifestName), options: .atomic)
        try csv(manifest).write(to: packageFolder.appending(path: "manifest.csv"), atomically: true, encoding: .utf8)
        try custodyReport(manifest).write(to: packageFolder.appending(path: "Chain of Custody.txt"), atomically: true, encoding: .utf8)
        return EvidencePackage(folder: packageFolder, manifest: manifest)
    }

    private static func entry(for url: URL, path: String) throws -> EvidenceManifest.Entry {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return EvidenceManifest.Entry(
            path: path,
            bytes: Int64(values.fileSize ?? 0),
            sha256: try EvidenceHasher.sha256(of: url),
            modified: values.contentModificationDate
        )
    }

    /// Zips a folder with the system's own archiver, the same one the Finder and Files use.
    private static func zip(_ folder: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: zipped, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError {
            throw error
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let name = info?["CFBundleName"] as? String ?? "Reddownloader"
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(name) \(version) (\(build))"
    }

    // MARK: - Reports

    static func csv(_ manifest: EvidenceManifest) -> String {
        let dateFormat = Date.ISO8601FormatStyle()
        var lines = ["path,bytes,sha256,modified_utc"]
        for entry in manifest.files + [manifest.archive].compactMap(\.self) {
            let path = entry.path.contains(where: { $0 == "," || $0 == "\"" }) ? "\"" + entry.path.replacing("\"", with: "\"\"") + "\"" : entry.path
            lines.append("\(path),\(entry.bytes),\(entry.sha256),\(entry.modified.map { dateFormat.format($0) } ?? "")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func custodyReport(_ manifest: EvidenceManifest) -> String {
        let dateFormat = Date.ISO8601FormatStyle()
        var lines = [
            "CHAIN OF CUSTODY",
            "================",
            "",
            "Source:        \(manifest.source)",
            "Folder:        \(manifest.sourceFolder)",
            "Packaged (UTC): \(dateFormat.format(manifest.created))",
            "Examiner:      \(manifest.custody.examiner.isEmpty ? "—" : manifest.custody.examiner)",
            "Case number:   \(manifest.custody.caseNumber.isEmpty ? "—" : manifest.custody.caseNumber)",
            "Software:      \(manifest.app)",
            "System:        \(manifest.system)",
            "Files:         \(manifest.files.count) (\(manifest.totalBytes.formatted(.byteCount(style: .file))))",
            ""
        ]
        if !manifest.custody.notes.isEmpty {
            lines += ["Notes:", manifest.custody.notes, ""]
        }
        if let archive = manifest.archive {
            lines += ["Archive:       \(archive.path)", "Archive SHA-256: \(archive.sha256)", ""]
        }
        lines += [
            "Every file's SHA-256 fingerprint is listed in manifest.csv and manifest.json. Any change",
            "to a file, however small, changes its fingerprint. Use Evidence Package › Verify in the app,",
            "or `shasum -a 256 <file>`, to confirm the files are unchanged.",
            "",
            "Custody log:",
            "\(dateFormat.format(manifest.created))  Package created by \(manifest.custody.examiner.isEmpty ? "unnamed examiner" : manifest.custody.examiner)"
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Verifying

    static func packages(for jobFolder: URL) -> [EvidencePackage] {
        let root = packagesFolder(for: jobFolder)
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return folders.compactMap { folder in
            guard
                let data = try? Data(contentsOf: folder.appending(path: manifestName)),
                let manifest = try? decoder.decode(EvidenceManifest.self, from: data),
                manifest.sourceFolder == jobFolder.lastPathComponent
            else { return nil }
            return EvidencePackage(folder: folder, manifest: manifest)
        }
        .sorted { $0.manifest.created > $1.manifest.created }
    }

    @concurrent
    static func verify(_ package: EvidencePackage, against jobFolder: URL, progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> EvidenceVerification {
        let current = Dictionary(uniqueKeysWithValues: files(in: jobFolder).map { ($0.path, $0.url) })
        var intact = 0
        var modified: [String] = []
        var missing: [String] = []
        for (offset, entry) in package.manifest.files.enumerated() {
            try Task.checkCancellation()
            if let url = current[entry.path] {
                if try EvidenceHasher.sha256(of: url) == entry.sha256 {
                    intact += 1
                } else {
                    modified.append(entry.path)
                }
            } else {
                missing.append(entry.path)
            }
            await progress(offset + 1, package.manifest.files.count)
        }
        let known = Set(package.manifest.files.map(\.path))
        let added = current.keys.filter { !known.contains($0) }.sorted()

        // The custody log records every check.
        let log = package.folder.appending(path: "Chain of Custody.txt")
        let result = EvidenceVerification(checked: .now, intact: intact, modified: modified, missing: missing, added: added)
        if let handle = try? FileHandle(forWritingTo: log) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            let line = "\(Date.ISO8601FormatStyle().format(result.checked))  Verified: \(intact) intact, \(modified.count) modified, \(missing.count) missing, \(added.count) added\n"
            try? handle.write(contentsOf: Data(line.utf8))
        }
        return result
    }
}
