import Foundation

nonisolated extension URL {
    /// Whether this is an absolute http or https URL with a host.
    var isWebURL: Bool {
        guard let scheme = scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && host() != nil
    }
}
