import Foundation
import UniformTypeIdentifiers
import Vision

/// Looks at saved images with Vision, entirely on device: it labels what's in them, reads any
/// text, and scores how appealing they are.
nonisolated enum MediaAnalyzer {
    /// Labels beyond this many per image are rarely useful for search.
    private static let maximumLabels = 6

    /// Analyzes every still image in `files`; videos are skipped.
    @concurrent static func analyze(_ files: [URL]) async -> MediaInsight {
        var insight = MediaInsight()
        for file in files where isStillImage(file) {
            guard !Task.isCancelled else { break }
            insight.merge(await analyzeImage(at: file))
        }
        return insight
    }

    private static func analyzeImage(at file: URL) async -> MediaInsight {
        var insight = MediaInsight()

        // A high-precision filter keeps only labels Vision is sure about, so search stays trustworthy.
        if let classifications = try? await ClassifyImageRequest().perform(on: file) {
            insight.labels = classifications
                .filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }
                .sorted { $0.confidence > $1.confidence }
                .prefix(maximumLabels)
                .map { $0.identifier.replacing("_", with: " ") }
        }

        var textRequest = RecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        if let observations = try? await textRequest.perform(on: file) {
            insight.text = observations
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
        }

        if let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: file) {
            // Screenshots and receipts can be sharp but dull, so they never count as highlights.
            insight.bestScore = aesthetics.isUtility ? min(aesthetics.overallScore, 0) : aesthetics.overallScore
        }

        return insight
    }

    private static func isStillImage(_ file: URL) -> Bool {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .gif)
    }
}
