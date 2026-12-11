import Foundation

/// Talks to an Ollama server, normally the one running on this Mac at `localhost:11434`.
/// Ollama streams newline-delimited JSON, one object per line.
nonisolated struct OllamaClient: Sendable {
    static let defaultServer = "http://localhost:11434"

    struct InstalledModel: Identifiable, Hashable, Sendable {
        let name: String
        let sizeBytes: Int64
        let parameterSize: String?
        var id: String { name }
    }

    /// How far a model download has got.
    struct PullProgress: Sendable {
        let status: String
        let completed: Int64
        let total: Int64

        var fraction: Double? {
            total > 0 ? Double(completed) / Double(total) : nil
        }
    }

    enum OllamaError: LocalizedError {
        case notRunning
        case server(String)

        var errorDescription: String? {
            switch self {
            case .notRunning:
                String(localized: "Ollama isn’t running. Open the Ollama app, or install it from ollama.com, then try again.")
            case .server(let message):
                String(localized: "Ollama: \(message)")
            }
        }
    }

    let baseURL: URL

    init(server: String) {
        baseURL = URL(string: server.trimmingCharacters(in: .whitespacesAndNewlines)) ?? URL(string: Self.defaultServer)!
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // Local models can take a while to load and to write long answers.
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 60 * 60 * 6
        return URLSession(configuration: configuration)
    }()

    /// The server's version, or `nil` when nothing answers.
    func version() async -> String? {
        var request = URLRequest(url: baseURL.appending(path: "api/version"))
        request.timeoutInterval = 3
        guard let (data, _) = try? await Self.session.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["version"] as? String
    }

    func installedModels() async throws -> [InstalledModel] {
        let data = try await send(URLRequest(url: baseURL.appending(path: "api/tags")))
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let models = json?["models"] as? [[String: Any]] ?? []
        return models.compactMap { model in
            guard let name = model["name"] as? String else { return nil }
            let details = model["details"] as? [String: Any]
            return InstalledModel(
                name: name,
                sizeBytes: (model["size"] as? NSNumber)?.int64Value ?? 0,
                parameterSize: details?["parameter_size"] as? String
            )
        }
        .sorted { $0.name < $1.name }
    }

    func delete(_ model: String) async throws {
        var request = URLRequest(url: baseURL.appending(path: "api/delete"))
        request.httpMethod = "DELETE"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model])
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await send(request)
    }

    /// Downloads a model, reporting progress as each layer arrives.
    func pull(_ model: String) -> AsyncThrowingStream<PullProgress, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: baseURL.appending(path: "api/pull"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "stream": true])

                    for try await json in try await lines(of: request) {
                        if let error = json["error"] as? String {
                            throw OllamaError.server(error)
                        }
                        continuation.yield(PullProgress(
                            status: json["status"] as? String ?? "",
                            completed: (json["completed"] as? NSNumber)?.int64Value ?? 0,
                            total: (json["total"] as? NSNumber)?.int64Value ?? 0
                        ))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Streams a chat answer from `model`, one piece of text at a time.
    func chat(model: String, system: String, messages: [AIChatMessage], contextLength: Int) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var turns: [[String: String]] = [["role": "system", "content": system]]
                    turns += messages.map { ["role": $0.role.rawValue, "content": $0.text] }

                    var request = URLRequest(url: baseURL.appending(path: "api/chat"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: [
                        "model": model,
                        "messages": turns,
                        "stream": true,
                        "options": ["num_ctx": contextLength]
                    ] as [String: Any])

                    for try await json in try await lines(of: request) {
                        if let error = json["error"] as? String {
                            throw OllamaError.server(error)
                        }
                        if let content = (json["message"] as? [String: Any])?["content"] as? String, !content.isEmpty {
                            continuation.yield(content)
                        }
                        if json["done"] as? Bool == true {
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Transport

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: request)
        } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .cannotFindHost || error.code == .timedOut {
            throw OllamaError.notRunning
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OllamaError.server(Self.message(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return data
    }

    /// Each line of a streamed response, parsed as a JSON object.
    private func lines(of request: URLRequest) async throws -> AsyncThrowingCompactMapSequence<AsyncLineSequence<URLSession.AsyncBytes>, [String: Any]> {
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await Self.session.bytes(for: request)
        } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .cannotFindHost {
            throw OllamaError.notRunning
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
            }
            throw OllamaError.server(Self.message(from: body) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return bytes.lines.compactMap { line in
            try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        }
    }

    private static func message(from data: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
    }
}
