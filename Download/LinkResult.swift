import Foundation

nonisolated struct LinkResult: Sendable {
    let linkID: PostLink.ID
    let status: LinkStatus
    let bytesSaved: Int64
    /// The files written for this link, e.g. to add to Photos afterwards.
    var savedFiles: [URL] = []

    var imagesSaved: Int {
        if case .finished(let saved, _, _, _, _) = status {
            saved
        } else {
            0
        }
    }
}
