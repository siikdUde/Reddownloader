import Charts
import NaturalLanguage
import SwiftUI
import Translation

/// Translates the open user's post titles, and text read from their images, into your language,
/// on device. Detects each text's language first, so a mixed-language account works too.
struct TranslatorPanel: View {
    @Environment(DownloadSession.self) private var session

    nonisolated struct Item: Identifiable, Sendable {
        let id: Int
        let text: String
        let language: Locale.Language?
        let source: String
        var translation: String?
    }

    @State private var items: [Item] = []
    @State private var includesImageText = true
    @State private var target = Locale.current.language
    @State private var queue: [Locale.Language] = []
    @State private var configuration: TranslationSession.Configuration?
    @State private var isTranslating = false
    @State private var query = ""
    @State private var failure: String?
    @State private var saved: URL?

    /// Languages in use, most common first, excluding the target language.
    private var languages: [(language: Locale.Language, count: Int)] {
        Dictionary(grouping: items.compactMap(\.language), by: { $0.minimalIdentifier })
            .compactMap { _, group in group.first.map { (language: $0, count: group.count) } }
            .sorted { $0.count > $1.count }
    }

    private var foreign: [Item] {
        items.filter { item in
            guard let language = item.language else { return false }
            return language.minimalIdentifier != target.minimalIdentifier
        }
    }

    private var shown: [Item] {
        query.isEmpty ? foreign : foreign.filter { $0.text.localizedStandardContains(query) || ($0.translation ?? "").localizedStandardContains(query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                controls
                if !languages.isEmpty {
                    InsightCard(title: "Languages Used", systemImage: "globe") {
                        Chart(languages.prefix(10), id: \.language.minimalIdentifier) { entry in
                            BarMark(x: .value("Texts", entry.count), y: .value("Language", name(entry.language)))
                                .foregroundStyle(entry.language.minimalIdentifier == target.minimalIdentifier ? Color.secondary.gradient : Color.accentColor.gradient)
                        }
                        .frame(height: Double(min(languages.count, 10)) * 26 + 20)
                    }
                }
                InsightCard(title: "Translations (\(shown.count))", systemImage: "character.book.closed") {
                    if foreign.isEmpty {
                        Text("Everything is already in \(name(target)).")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(shown.prefix(300)) { item in
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(item.language.map(name) ?? "?") · \(item.source)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(item.text)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.translation ?? "—")
                                .foregroundStyle(item.translation == nil ? .secondary : .primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Divider()
                    }
                }
                if let saved {
                    Label("Saved \(saved.lastPathComponent)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding()
        }
        .searchable(text: $query, prompt: "Search originals and translations")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(!foreign.contains { $0.translation != nil })
            }
        }
        .task(id: includesImageText) {
            items = await gather()
        }
        .translationTask(configuration) { translationSession in
            await translateGroup(with: translationSession)
        }
    }

    private var controls: some View {
        InsightCard(title: "Translate", systemImage: "translate") {
            Toggle("Include text read from images (run Text Finder first)", isOn: $includesImageText)
            HStack {
                Picker("Into", selection: $target) {
                    ForEach(targetChoices, id: \.minimalIdentifier) { language in
                        Text(name(language)).tag(language)
                    }
                }
                .fixedSize()
                Spacer()
                if isTranslating {
                    ProgressView()
                        .controlSize(.small)
                    Text("Translating from \(queue.first.map(name) ?? "…")")
                        .foregroundStyle(.secondary)
                } else {
                    Button("Translate \(foreign.count) Texts", systemImage: "translate", action: start)
                        .buttonStyle(.glassProminent)
                        .disabled(foreign.isEmpty)
                }
            }
            Text("Translation runs on this device. The first time, the system may ask to download each language.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let failure {
                Text(failure)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var targetChoices: [Locale.Language] {
        var choices = [Locale.current.language]
        for identifier in ["en", "es", "fr", "de", "pt", "it", "ru", "zh-Hans", "ja", "ko", "ar", "tr", "uk", "pl", "nl"] {
            let language = Locale.Language(identifier: identifier)
            if !choices.contains(where: { $0.minimalIdentifier == language.minimalIdentifier }) {
                choices.append(language)
            }
        }
        return choices
    }

    private func name(_ language: Locale.Language) -> String {
        Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
    }

    // MARK: - Gathering

    private func gather() async -> [Item] {
        var texts: [(String, String)] = (session.profile?.links ?? []).compactMap { link in
            guard let title = link.redditPost?.title, !title.isEmpty else { return nil }
            return (title, String(localized: "Title"))
        }
        if includesImageText, let folder = session.jobFolder {
            struct Entry: Codable { let lines: [String] }
            let cache = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: folder.appending(path: TextScan.cacheName)))) ?? [:]
            for (file, entry) in cache where !entry.lines.isEmpty {
                texts.append((entry.lines.joined(separator: " "), file))
            }
        }
        let collected = texts
        return await Task.detached {
            let recognizer = NLLanguageRecognizer()
            return collected.enumerated().map { index, pair in
                recognizer.reset()
                recognizer.processString(pair.0)
                // Very short texts are too ambiguous to guess.
                let language = pair.0.count >= 12 ? recognizer.dominantLanguage.map { Locale.Language(identifier: $0.rawValue) } : nil
                return Item(id: index, text: pair.0, language: language, source: pair.1)
            }
        }.value
    }

    // MARK: - Translating

    /// Translation batches must all be in one language, so each language is translated in turn.
    private func start() {
        failure = nil
        queue = languages.map(\.language).filter { $0.minimalIdentifier != target.minimalIdentifier }
        guard let first = queue.first else { return }
        isTranslating = true
        configuration = TranslationSession.Configuration(source: first, target: target)
    }

    private func translateGroup(with translationSession: TranslationSession) async {
        guard let source = queue.first else { return }
        let group = items.filter { $0.language?.minimalIdentifier == source.minimalIdentifier && $0.translation == nil }
        let requests = group.map { TranslationSession.Request(sourceText: $0.text, clientIdentifier: String($0.id)) }
        do {
            for try await response in translationSession.translate(batch: requests) {
                if let id = response.clientIdentifier.flatMap(Int.init), let index = items.firstIndex(where: { $0.id == id }) {
                    items[index].translation = response.targetText
                }
            }
        } catch {
            failure = String(localized: "Couldn’t translate from \(name(source)): \(error.localizedDescription)")
        }
        queue.removeFirst()
        if let next = queue.first {
            configuration = TranslationSession.Configuration(source: next, target: target)
        } else {
            isTranslating = false
        }
    }

    private func saveCSV() {
        guard let folder = session.jobFolder else { return }
        var lines = ["source,language,original,translation"]
        for item in foreign {
            lines.append([item.source, item.language?.minimalIdentifier ?? "", item.text, item.translation ?? ""].map(ResearchCache.csvField).joined(separator: ","))
        }
        let file = folder.appending(path: "Translations (\(target.minimalIdentifier)).csv")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            saved = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
