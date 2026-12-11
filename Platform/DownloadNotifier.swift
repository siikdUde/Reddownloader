import Foundation
import UserNotifications

/// Posts a notification when downloads finish, so long jobs can run while the user does
/// something else. The system only shows it while the app is in the background.
nonisolated enum DownloadNotifier {
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func notifyFinished(jobs: [FinishedJob]) async {
        guard !jobs.isEmpty else { return }

        let files = jobs.reduce(0) { $0 + $1.filesSaved }
        let bytes = jobs.reduce(Int64(0)) { $0 + $1.bytesSaved }
        let failed = jobs.reduce(0) { $0 + $1.failedCount }

        let content = UNMutableNotificationContent()
        content.title = jobs.count == 1
            ? String(localized: "\(jobs[0].title) Downloaded")
            : String(localized: "\(jobs.count) Jobs Downloaded")
        var body = String(localized: "\(files) files saved · \(bytes.formatted(.byteCount(style: .file)))")
        if failed > 0 {
            body += "\n" + String(localized: "\(failed) posts couldn’t be downloaded.")
        }
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
