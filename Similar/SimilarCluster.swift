import Foundation

/// A group of images that look alike, largest file first.
nonisolated struct SimilarCluster: Identifiable, Sendable {
    let images: [ImageFingerprint]
    var id: URL { images[0].file }

    /// The copy worth keeping: the biggest file, usually the highest quality.
    var keeper: ImageFingerprint {
        images[0]
    }

    var extras: [ImageFingerprint] {
        Array(images.dropFirst())
    }

    var wastedBytes: Int64 {
        extras.reduce(0) { $0 + $1.bytes }
    }

    /// Groups fingerprints whose hashes differ by at most `threshold` bits, joining chains of
    /// near-matches with union-find. Single images aren't returned.
    static func clusters(from prints: [ImageFingerprint], threshold: Int) -> [SimilarCluster] {
        var parent = Array(prints.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        for first in prints.indices {
            for second in prints.indices where second > first && prints[first].distance(to: prints[second]) <= threshold {
                parent[root(second)] = root(first)
            }
        }
        return Dictionary(grouping: prints.indices, by: root).values
            .filter { $0.count > 1 }
            .map { SimilarCluster(images: $0.map { prints[$0] }.sorted { $0.bytes > $1.bytes }) }
            .sorted { $0.images.count > $1.images.count }
    }
}
