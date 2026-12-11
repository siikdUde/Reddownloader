#if os(iOS)
import BackgroundTasks
import Foundation

/// Keeps a download going after the user leaves the app, using a continued processing task.
/// The system shows its progress in a Live Activity, where the user can also stop it.
final class BackgroundDownloadActivity {
    /// Listed under `BGTaskSchedulerPermittedIdentifiers` in the Info.plist.
    private static let identifier = "\(Bundle.main.bundleIdentifier ?? "Reddownloader").download"

    /// Called when the user stops the download from the Live Activity, or the system ends it.
    var onExpiration: () -> Void = {}

    private var task: BGContinuedProcessingTask?
    private var isRegistered = false
    /// Whether a download is running, so a task that starts after it finished ends straight away.
    private var isActive = false

    private var title = ""
    private var subtitle = ""
    private var completed = 0
    private var total = 0

    /// Asks the system to keep the download running in the background. Must be called in
    /// response to the user's action, such as tapping Download.
    func begin(title: String, subtitle: String) {
        registerIfNeeded()
        isActive = true
        update(title: title, subtitle: subtitle, completed: 0, total: 0)

        let request = BGContinuedProcessingTaskRequest(identifier: Self.identifier, title: title, subtitle: subtitle)
        // The download runs in the foreground regardless, so a task that can't start now isn't useful later.
        request.strategy = .fail
        Task {
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } catch {
                // Without the task, the download still runs for as long as the app stays open.
            }
        }
    }

    func update(title: String, subtitle: String, completed: Int, total: Int) {
        self.title = title
        self.subtitle = subtitle
        self.completed = completed
        self.total = total
        apply()
    }

    func end(success: Bool) {
        isActive = false
        task?.setTaskCompleted(success: success)
        task = nil
    }

    private func registerIfNeeded() {
        guard !isRegistered else { return }
        // The handler runs on the main queue, so it can safely reach main-actor state.
        isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                self?.attach(task)
            }
        }
    }

    private func attach(_ task: BGTask) {
        guard let task = task as? BGContinuedProcessingTask else { return }
        guard isActive else {
            task.setTaskCompleted(success: true)
            return
        }

        self.task = task
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.expire()
            }
        }
        apply()
    }

    private func expire() {
        task?.setTaskCompleted(success: false)
        task = nil
        isActive = false
        onExpiration()
    }

    /// Shows the latest progress in the Live Activity. Accurate progress matters, because the
    /// system offers to stop tasks that look stuck.
    private func apply() {
        guard let task else { return }
        task.progress.totalUnitCount = Int64(max(total, 1))
        task.progress.completedUnitCount = Int64(completed)
        task.updateTitle(title, subtitle: subtitle)
    }
}
#endif
