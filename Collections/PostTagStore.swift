import Foundation
import Observation

/// What someone noted about one post: tags, a star rating, and free-form notes.
nonisolated struct PostAnnotation: Codable, Hashable, Sendable {
    var tags: [String] = []
    var rating = 0
    var note = ""
    var updated = Date.now

    var isEmpty: Bool {
        tags.isEmpty && rating == 0 && note.isEmpty
    }
}

/// Tags, ratings, and notes on posts, kept per job and saved in Application Support so they
/// last between launches.
@Observable
final class PostTagStore {
    private(set) var annotations: [String: PostAnnotation] = [:]

    @ObservationIgnored private let file: URL

    init(file: URL = URL.applicationSupportDirectory.appending(path: "PostAnnotations.json")) {
        self.file = file
        if let data = try? Data(contentsOf: file) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            annotations = (try? decoder.decode([String: PostAnnotation].self, from: data)) ?? [:]
        }
    }

    static func key(job: String, postID: String) -> String {
        "\(job.lowercased())|\(postID)"
    }

    func annotation(job: String, postID: String) -> PostAnnotation {
        annotations[Self.key(job: job, postID: postID)] ?? PostAnnotation()
    }

    func update(job: String, postIDs: some Sequence<String>, _ change: (inout PostAnnotation) -> Void) {
        for postID in postIDs {
            let key = Self.key(job: job, postID: postID)
            var annotation = annotations[key] ?? PostAnnotation()
            change(&annotation)
            annotation.tags = Array(NSOrderedSet(array: annotation.tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })) as? [String] ?? annotation.tags
            annotation.updated = .now
            annotations[key] = annotation.isEmpty ? nil : annotation
        }
        save()
    }

    /// Every tag used anywhere, most used first, for suggestions.
    var allTags: [String] {
        var counts: [String: Int] = [:]
        for annotation in annotations.values {
            for tag in annotation.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(annotations).write(to: file, options: .atomic)
        } catch {
            // Annotations stay in memory; the next change tries to save again.
        }
    }
}
