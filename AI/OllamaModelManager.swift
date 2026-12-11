import Foundation
import Observation

/// Keeps track of the Ollama server and its models, and runs model downloads. It lives for the
/// whole app, so a download keeps going when Settings is closed.
@Observable
final class OllamaModelManager {
    /// The server's version, or `nil` when it isn't reachable.
    private(set) var serverVersion: String?
    private(set) var installed: [OllamaClient.InstalledModel] = []
    private(set) var isRefreshing = false
    /// Downloads in progress, by model name.
    private(set) var downloads: [String: OllamaClient.PullProgress] = [:]
    var errorMessage: String?

    @ObservationIgnored private var downloadTasks: [String: Task<Void, Never>] = [:]

    private var client: OllamaClient {
        OllamaClient(server: UserDefaults.standard.string(forKey: AppPreferences.ollamaServerKey) ?? OllamaClient.defaultServer)
    }

    var isRunning: Bool {
        serverVersion != nil
    }

    func isInstalled(_ model: String) -> Bool {
        installed.contains { $0.name == model || $0.name == model + ":latest" }
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        let client = client
        serverVersion = await client.version()
        guard serverVersion != nil else {
            installed = []
            return
        }
        do {
            installed = try await client.installedModels()
            chooseModelIfNeeded()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Starts downloading `model`, and makes it the chosen model once it arrives if none is chosen.
    func download(_ model: String) {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, downloadTasks[name] == nil else { return }
        downloads[name] = OllamaClient.PullProgress(status: String(localized: "Starting…"), completed: 0, total: 0)
        let client = client

        downloadTasks[name] = Task {
            do {
                for try await progress in client.pull(name) {
                    downloads[name] = progress
                }
                downloads[name] = nil
                await refresh()
                if UserDefaults.standard.string(forKey: AppPreferences.ollamaModelKey)?.isEmpty ?? true {
                    UserDefaults.standard.set(name, forKey: AppPreferences.ollamaModelKey)
                }
            } catch is CancellationError {
                downloads[name] = nil
            } catch {
                downloads[name] = nil
                errorMessage = error.localizedDescription
            }
            downloadTasks[name] = nil
        }
    }

    func cancelDownload(_ model: String) {
        downloadTasks[model]?.cancel()
    }

    func delete(_ model: String) async {
        do {
            try await client.delete(model)
            if UserDefaults.standard.string(forKey: AppPreferences.ollamaModelKey) == model {
                UserDefaults.standard.removeObject(forKey: AppPreferences.ollamaModelKey)
            }
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Picks the largest installed model when none is chosen yet, so AI works straight away.
    private func chooseModelIfNeeded() {
        let defaults = UserDefaults.standard
        let current = defaults.string(forKey: AppPreferences.ollamaModelKey) ?? ""
        if current.isEmpty || !installed.contains(where: { $0.name == current }),
           let largest = installed.max(by: { $0.sizeBytes < $1.sizeBytes }) {
            defaults.set(largest.name, forKey: AppPreferences.ollamaModelKey)
        }
    }
}
