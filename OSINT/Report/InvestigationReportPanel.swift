import SwiftUI
import WebKit

/// Builds one comprehensive report on the open account from every analysis in the app, as a
/// self-contained web page or PDF, with a methodology appendix listing each source.
struct InvestigationReportPanel: View {
    @Environment(DownloadSession.self) private var session

    @AppStorage("evidenceExaminer") private var examiner = ""
    @State private var sections = InvestigationReport.Sections()
    @State private var status: String?
    @State private var htmlFile: URL?
    @State private var pdfFile: URL?
    @State private var availability: [String: String] = [:]

    private var username: String { session.profile?.username ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                InsightCard(title: "Report on u/\(username)", systemImage: "doc.text.magnifyingglass") {
                    Text("Combines everything gathered so far. Sections that need data from another tool say so; run that tool first to include it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    TextField("Examiner name", text: $examiner)
                        .textFieldStyle(.roundedBorder)
                }

                InsightCard(title: "Sections", systemImage: "list.bullet.rectangle") {
                    toggle("Overview and communities", $sections.overview, key: "overview")
                    toggle("Activity charts", $sections.activity, key: "activity")
                    toggle("Posting forecast", $sections.forecast, key: "forecast")
                    toggle("Archived comments", $sections.comments, key: "comments")
                    toggle("Linked domains", $sections.domains, key: "domains")
                    toggle("Coordination with saved accounts", $sections.coordination, key: "coordination")
                    toggle("Deleted, removed, and hidden posts", $sections.takedowns, key: "takedowns")
                    toggle("Research notes", $sections.notes, key: "notes")
                    toggle("Evidence packages", $sections.evidence, key: "evidence")
                }

                HStack(spacing: 12) {
                    if let status {
                        ProgressView()
                            .controlSize(.small)
                        Text(status)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Build Report", systemImage: "doc.badge.gearshape") {
                            Task { await build(pdf: false) }
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        Button("Build Report and PDF", systemImage: "doc.richtext") {
                            Task { await build(pdf: true) }
                        }
                        .controlSize(.large)
                    }
                }

                if htmlFile != nil || pdfFile != nil {
                    InsightCard(title: "Saved", systemImage: "checkmark.circle") {
                        ForEach([htmlFile, pdfFile].compactMap(\.self), id: \.self) { file in
                            HStack {
                                Image(systemName: file.pathExtension == "pdf" ? "doc.richtext.fill" : "safari.fill")
                                    .foregroundStyle(.tint)
                                Text(file.lastPathComponent)
                                Spacer()
                                Button("Quick Look", systemImage: "eye") {
                                    session.preview(file, among: [htmlFile, pdfFile].compactMap(\.self))
                                }
                                Button(FileRevealer.actionTitle, systemImage: "folder") {
                                    FileRevealer.reveal([file])
                                }
                                .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .padding()
        }
        .task {
            checkAvailability()
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ isOn: Binding<Bool>, key: String) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading) {
                Text(title)
                if let note = availability[key] {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private struct CachedComments: Codable { let comments: [ArchivedComment] }

    private func checkAvailability() {
        if ResearchCache.load(CachedComments.self, from: "comments-\(username.lowercased()).json") == nil {
            availability["comments"] = String(localized: "Read their comments in Comment Explorer to include this.")
        }
        if (ResearchCache.load([String: DomainRecord].self, from: "rdap.json") ?? [:]).isEmpty {
            availability["domains"] = String(localized: "Look up registrations in Domain Intelligence for dates and registrars.")
        }
        if let folder = session.jobFolder, EvidencePackager.packages(for: folder).isEmpty {
            availability["evidence"] = String(localized: "No evidence packages yet; make one in Evidence Package.")
        }
    }

    // MARK: - Building

    private func build(pdf: Bool) async {
        guard let profile = session.profile, let folder = session.jobFolder else { return }
        htmlFile = nil
        pdfFile = nil
        status = String(localized: "Gathering…")

        let comments = ResearchCache.load(CachedComments.self, from: "comments-\(profile.username.lowercased()).json")?.comments
        let records = ResearchCache.load([String: DomainRecord].self, from: "rdap.json") ?? [:]
        let domains = DomainIntel.mentions(links: profile.links, comments: comments ?? [], imageTexts: []).map { mention in
            (domain: mention.domain, links: mention.count, registered: records[mention.domain]?.registered, registrar: records[mention.domain]?.registrar)
        }
        let takedowns = profile.links.compactMap { link -> (title: String, subreddit: String, date: Date?, visibility: String)? in
            guard let post = link.redditPost, post.visibility != .visible else { return nil }
            return (post.title, post.subreddit, post.created, String(localized: post.visibility.title))
        }
        let name = profile.username.lowercased()
        let notes = ResearchLog().entries.filter { $0.account?.lowercased() == name }
        let cases = session.cases.cases.filter { $0.members.contains(name) }.map(\.name)

        var coordination: [CoordinationAnalysis.Pair] = []
        if sections.coordination {
            status = String(localized: "Comparing with saved accounts…")
            let snapshots = await SnapshotStore.all()
            var settings = CoordinationAnalysis.Settings()
            settings.comparesImages = false
            let analysis = await CoordinationAnalysis.run(snapshots: snapshots, imageFolders: [:], settings: settings) { _, _ in }
            coordination = analysis.pairs.filter { $0.first == name || $0.second == name }
        }

        status = String(localized: "Writing…")
        let inputs = InvestigationReport.Inputs(
            username: profile.username,
            intel: ProfileIntel(profile: profile),
            dates: profile.links.compactMap { $0.redditPost?.created },
            takedowns: takedowns,
            comments: comments,
            domains: domains,
            coordination: coordination,
            notes: notes,
            packages: EvidencePackager.packages(for: folder),
            cases: cases,
            examiner: examiner,
            scannedArchive: profile.scannedArchive
        )
        let sections = sections
        let html = await Task.detached { InvestigationReport.html(inputs, sections: sections) }.value

        let base = "Investigation Report - u-\(profile.username) \(Date.now.formatted(.iso8601.year().month().day()))"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "\(base).html")
            try html.write(to: file, atomically: true, encoding: .utf8)
            htmlFile = file
            if pdf {
                status = String(localized: "Making PDF…")
                let pdfURL = folder.appending(path: "\(base).pdf")
                try await Self.renderPDF(html).write(to: pdfURL, options: .atomic)
                pdfFile = pdfURL
            }
            FileRevealer.reveal([pdfFile ?? file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
        status = nil
    }

    /// Lays the page out in a hidden web view and prints it to PDF.
    private static func renderPDF(_ html: String) async throws -> Data {
        let webView = OffscreenWebView.make(height: 1400)
        webView.loadHTMLString(html, baseURL: nil)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(15)
        try await Task.sleep(for: .milliseconds(200))
        while webView.isLoading, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        return try await webView.pdf(configuration: WKPDFConfiguration())
    }
}
