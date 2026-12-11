import SwiftUI

/// Seals the job's downloads into an evidence package (SHA-256 fingerprints of every file, a
/// chain-of-custody record, and optionally a ZIP) and later checks that nothing has changed.
struct EvidencePackagePanel: View {
    @Environment(DownloadSession.self) private var session

    @AppStorage("evidenceExaminer") private var examiner = ""
    @State private var caseNumber = ""
    @State private var notes = ""
    @State private var includesArchive = true
    @State private var packages: [EvidencePackage] = []
    @State private var status: (message: String, done: Int, total: Int)?
    @State private var verifications: [URL: EvidenceVerification] = [:]
    @State private var verifying: URL?
    @State private var task: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                Text("A package records a SHA-256 fingerprint of every file in \(session.jobFolder?.lastPathComponent ?? "the job’s folder"), who packaged it, and when. Anyone can later prove the files are exactly as they were downloaded.")
                    .foregroundStyle(.secondary)

                InsightCard(title: "New Package", systemImage: "shippingbox") {
                    TextField("Examiner", text: $examiner)
                    TextField("Case or reference number", text: $caseNumber)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                    Toggle("Include a ZIP of the folder", isOn: $includesArchive)
                    HStack(spacing: 12) {
                        if status == nil {
                            Button("Create Package", systemImage: "seal", action: build)
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                        } else {
                            Button("Stop", systemImage: "stop.fill") {
                                task?.cancel()
                            }
                        }
                        if let status {
                            VStack(alignment: .leading) {
                                ProgressView(value: Double(status.done), total: Double(max(status.total, 1)))
                                    .frame(maxWidth: 260)
                                Text("\(status.message)… \(status.done) of \(status.total)")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)

                InsightCard(title: "Packages (\(packages.count))", systemImage: "archivebox") {
                    if packages.isEmpty {
                        Text("No packages for this job yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(packages) { package in
                        packageRow(package)
                        if package.id != packages.last?.id {
                            Divider()
                        }
                    }
                }
            }
            .padding()
            .animation(Theme.animation, value: packages.count)
        }
        .task {
            reload()
        }
        .onDisappear {
            task?.cancel()
        }
    }

    private func packageRow(_ package: EvidencePackage) -> some View {
        let manifest = package.manifest
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(manifest.created, format: .dateTime.year().month().day().hour().minute())
                        .bold()
                    Text("\(manifest.files.count) files · \(manifest.totalBytes.formatted(.byteCount(style: .file)))\(manifest.custody.caseNumber.isEmpty ? "" : " · \(manifest.custody.caseNumber)")\(manifest.custody.examiner.isEmpty ? "" : " · \(manifest.custody.examiner)")")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if verifying == package.id {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Verify", systemImage: "checkmark.shield") {
                        verify(package)
                    }
                    .disabled(verifying != nil || status != nil)
                }
                Button(FileRevealer.actionTitle, systemImage: "folder") {
                    FileRevealer.reveal([package.folder])
                }
                .labelStyle(.iconOnly)
            }
            if let archive = manifest.archive {
                Text("ZIP SHA-256 \(archive.sha256)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let result = verifications[package.id] {
                verificationView(result)
            }
        }
    }

    @ViewBuilder
    private func verificationView(_ result: EvidenceVerification) -> some View {
        Label {
            Text(result.isIntact ? "All \(result.intact) files are unchanged." : "\(result.modified.count) changed and \(result.missing.count) missing since packaging.")
        } icon: {
            Image(systemName: result.isIntact ? "checkmark.seal.fill" : "xmark.seal.fill")
                .foregroundStyle(result.isIntact ? .green : .red)
                .symbolEffect(.bounce, value: result.checked)
        }
        .font(.callout.bold())
        if !result.modified.isEmpty {
            fileList("Changed", files: result.modified, tint: .red)
        }
        if !result.missing.isEmpty {
            fileList("Missing", files: result.missing, tint: .orange)
        }
        if !result.added.isEmpty {
            fileList("Added since", files: result.added, tint: .blue)
        }
    }

    private func fileList(_ title: LocalizedStringKey, files: [String], tint: Color) -> some View {
        DisclosureGroup {
            ForEach(files.prefix(100), id: \.self) { file in
                Text(file)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text("\(Text(title)) (\(files.count))")
                .foregroundStyle(tint)
        }
    }

    private func reload() {
        guard let folder = session.jobFolder else { return }
        packages = EvidencePackager.packages(for: folder)
    }

    private func build() {
        guard let folder = session.jobFolder else { return }
        let custody = CustodyInfo(examiner: examiner, caseNumber: caseNumber, notes: notes)
        let source = session.jobTitle
        let includesArchive = includesArchive
        status = (String(localized: "Starting"), 0, 1)
        task = Task {
            do {
                let package = try await EvidencePackager.build(jobFolder: folder, source: source, custody: custody, includesArchive: includesArchive) { message, done, total in
                    await MainActor.run {
                        status = (message, done, total)
                    }
                }
                reload()
                FileRevealer.reveal([package.folder])
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            status = nil
        }
    }

    private func verify(_ package: EvidencePackage) {
        guard let folder = session.jobFolder else { return }
        verifying = package.id
        task = Task {
            do {
                verifications[package.id] = try await EvidencePackager.verify(package, against: folder) { _, _ in }
            } catch is CancellationError {
            } catch {
                session.errorMessage = error.localizedDescription
            }
            verifying = nil
        }
    }
}
