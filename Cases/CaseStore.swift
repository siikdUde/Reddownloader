import Foundation
import Observation

/// Every investigation case, saved to the app's Application Support folder after each change.
@Observable
final class CaseStore {
    private(set) var cases: [InvestigationCase] = [] {
        didSet { save() }
    }

    nonisolated private static var file: URL {
        URL.applicationSupportDirectory.appending(path: "Cases", directoryHint: .isDirectory).appending(path: "cases.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.file),
           let saved = try? JSONDecoder().decode([InvestigationCase].self, from: data) {
            cases = saved
        }
    }

    @discardableResult
    func create(named name: String, members: [String] = []) -> InvestigationCase {
        var new = InvestigationCase(name: name.isEmpty ? String(localized: "Untitled Case") : name)
        new.members = members.map { $0.lowercased() }
        cases.insert(new, at: 0)
        return new
    }

    func update(_ updated: InvestigationCase) {
        guard let index = cases.firstIndex(where: { $0.id == updated.id }) else { return }
        cases[index] = updated
    }

    func delete(_ id: InvestigationCase.ID) {
        cases.removeAll { $0.id == id }
    }

    func addMember(_ username: String, to id: InvestigationCase.ID) {
        guard let index = cases.firstIndex(where: { $0.id == id }) else { return }
        let name = username.lowercased()
        if !cases[index].members.contains(name) {
            cases[index].members.append(name)
        }
    }

    func removeMember(_ username: String, from id: InvestigationCase.ID) {
        guard let index = cases.firstIndex(where: { $0.id == id }) else { return }
        cases[index].members.removeAll { $0 == username.lowercased() }
    }

    /// Pins a post to a case, adding its author as a member if needed.
    func pin(_ link: PostLink, by username: String, to id: InvestigationCase.ID) {
        guard let index = cases.firstIndex(where: { $0.id == id }), let post = link.redditPost else { return }
        guard !cases[index].evidence.contains(where: { $0.postID == post.postID && $0.username == username.lowercased() }) else { return }
        cases[index].evidence.insert(EvidenceItem(
            username: username.lowercased(),
            postID: post.postID,
            title: post.title,
            subreddit: post.subreddit,
            created: post.created,
            visibility: post.visibility.rawValue,
            url: link.url
        ), at: 0)
        addMember(username, to: id)
    }

    func unpin(_ itemID: EvidenceItem.ID, from id: InvestigationCase.ID) {
        guard let index = cases.firstIndex(where: { $0.id == id }) else { return }
        cases[index].evidence.removeAll { $0.id == itemID }
    }

    private func save() {
        let cases = cases
        Task {
            await Self.write(cases)
        }
    }

    @concurrent
    private static func write(_ cases: [InvestigationCase]) async {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(cases).write(to: file, options: .atomic)
    }
}
