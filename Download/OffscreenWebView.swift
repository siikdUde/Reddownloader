import Foundation
import WebKit

/// Shared setup for the hidden web views that render Reddit pages.
enum OffscreenWebView {
    /// How long one JavaScript call may take before it counts as failed.
    nonisolated static let scriptTimeout = Duration.seconds(8)

    /// A web view that keeps running while it isn't in a window. WebKit's default is to suspend
    /// such web views, which made a second profile load hang forever at "Connecting…".
    static func make(height: Double) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // The default store keeps Reddit's cookies, so later pages usually load straight away.
        configuration.websiteDataStore = .default()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.inactiveSchedulingPolicy = .none
        return WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: height), configuration: configuration)
    }

    /// Runs `script`, returning `nil` if it fails or doesn't answer within `timeout`, so a stalled
    /// page can never stop a reader from checking its own deadline.
    static func evaluate(_ script: String, in webView: WKWebView, timeout: Duration = scriptTimeout) async -> Any? {
        let race = ScriptRace()
        return await withCheckedContinuation { continuation in
            race.continuation = continuation
            webView.evaluateJavaScript(script) { result, _ in
                race.finish(with: result)
            }
            race.timeout = Task {
                try? await Task.sleep(for: timeout)
                race.finish(with: nil)
            }
        }
    }
}

/// Resumes a script's continuation once, with whichever of the result or the timeout comes first.
private final class ScriptRace {
    var continuation: CheckedContinuation<Any?, Never>?
    /// Stopped as soon as the script answers, so finished calls don't leave timers sleeping.
    var timeout: Task<Void, Never>?

    func finish(with result: Any?) {
        continuation?.resume(returning: result)
        continuation = nil
        timeout?.cancel()
        timeout = nil
    }
}
