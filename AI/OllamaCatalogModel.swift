import Foundation

/// A well-known open model in the Ollama library, with how much memory it needs.
nonisolated struct OllamaCatalogModel: Identifiable, Hashable, Sendable {
    /// The name Ollama pulls it by, e.g. `qwen3:14b`.
    let id: String
    let name: String
    /// Download size, roughly what it takes in memory.
    let sizeGB: Double
    let summary: String

    /// How well this model suits the machine.
    enum Fit: Comparable, Sendable {
        case tooLarge, tight, comfortable
    }

    func fit(on machine: MachineProfile) -> Fit {
        if sizeGB > machine.modelBudgetGB {
            return .tooLarge
        }
        return sizeGB > machine.modelBudgetGB * 0.7 ? .tight : .comfortable
    }

    /// Well-regarded models across sizes, smallest first. Any other model in the Ollama library
    /// can be downloaded by name in Settings.
    static let catalog: [OllamaCatalogModel] = [
        .init(id: "llama3.2:3b", name: "Llama 3.2 3B", sizeGB: 2.0, summary: "Small and quick. Fine for short summaries on any Mac."),
        .init(id: "gemma3:4b", name: "Gemma 3 4B", sizeGB: 3.3, summary: "Compact model from Google with good writing for its size."),
        .init(id: "qwen3:8b", name: "Qwen 3 8B", sizeGB: 5.2, summary: "Strong all-rounder that reasons well about data."),
        .init(id: "llama3.1:8b", name: "Llama 3.1 8B", sizeGB: 4.9, summary: "Reliable general model from Meta."),
        .init(id: "gemma3:12b", name: "Gemma 3 12B", sizeGB: 8.1, summary: "Noticeably better analysis; needs 16 GB or more."),
        .init(id: "qwen3:14b", name: "Qwen 3 14B", sizeGB: 9.3, summary: "Excellent at structured analysis and following instructions."),
        .init(id: "phi4:14b", name: "Phi-4 14B", sizeGB: 9.1, summary: "Microsoft’s careful reasoner; concise answers."),
        .init(id: "gpt-oss:20b", name: "gpt-oss 20B", sizeGB: 14, summary: "OpenAI’s open model; strong reasoning, fast for its size."),
        .init(id: "mistral-small:24b", name: "Mistral Small 24B", sizeGB: 14, summary: "Polished writing and long answers."),
        .init(id: "gemma3:27b", name: "Gemma 3 27B", sizeGB: 17, summary: "High quality; wants 32 GB or more."),
        .init(id: "qwen3:30b", name: "Qwen 3 30B (MoE)", sizeGB: 19, summary: "Mixture-of-experts: big-model quality at mid-size speed."),
        .init(id: "qwen3:32b", name: "Qwen 3 32B", sizeGB: 20, summary: "Top-tier analysis for 32 GB+ Macs."),
        .init(id: "llama3.3:70b", name: "Llama 3.3 70B", sizeGB: 43, summary: "Very capable; needs 64 GB or more."),
        .init(id: "gpt-oss:120b", name: "gpt-oss 120B", sizeGB: 65, summary: "Near frontier quality; for 96 GB+ machines.")
    ]

    /// The best few models for a machine: the largest that fit comfortably first.
    static func recommendations(for machine: MachineProfile) -> [Recommendation] {
        let fitting = catalog.filter { $0.fit(on: machine) != .tooLarge }.sorted { $0.sizeGB > $1.sizeGB }
        guard let best = fitting.first else { return [] }
        var picks = [Recommendation(model: best, role: .best)]
        // Balanced: the largest that's at most about half of the best, for quicker answers.
        if let balanced = fitting.first(where: { $0.sizeGB <= best.sizeGB * 0.55 && $0.id != best.id }) {
            picks.append(Recommendation(model: balanced, role: .balanced))
        }
        if let fastest = fitting.last, !picks.contains(where: { $0.model.id == fastest.id }) {
            picks.append(Recommendation(model: fastest, role: .fastest))
        }
        return picks
    }

    struct Recommendation: Identifiable, Sendable {
        enum Role: Sendable {
            case best, balanced, fastest

            var title: LocalizedStringResource {
                switch self {
                case .best: "Best quality"
                case .balanced: "Balanced"
                case .fastest: "Fastest"
                }
            }
        }

        let model: OllamaCatalogModel
        let role: Role
        var id: String { model.id }
    }
}
