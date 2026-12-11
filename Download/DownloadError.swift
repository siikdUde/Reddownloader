import Foundation

nonisolated enum DownloadError: LocalizedError {
    case badStatus(Int)
    case notAnImage
    case redditPageTimedOut
    case redditPostRemoved
    case redditProfileNotFound(String)
    case redditProfileSuspended(String)
    case redditRateLimited
    case archiveUnavailable
    case noVideoStream
    case videoMergeFailed
    case mediaNotFound

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            "The server responded with HTTP \(code)."
        case .notAnImage:
            "The response wasn’t an image."
        case .redditPageTimedOut:
            "The Reddit post didn’t finish loading."
        case .redditPostRemoved:
            "The Reddit post was removed."
        case .redditProfileNotFound(let name):
            "Reddit has no account named u/\(name)."
        case .redditProfileSuspended(let name):
            "The Reddit account u/\(name) is suspended."
        case .redditRateLimited:
            "Reddit is limiting requests right now. Wait a minute, then try again."
        case .archiveUnavailable:
            "The Reddit archive isn’t responding. Try the scan again later."
        case .noVideoStream:
            "The video has no downloadable stream."
        case .videoMergeFailed:
            "The video and its sound couldn’t be joined."
        case .mediaNotFound:
            "The media host didn’t return the file."
        }
    }
}
