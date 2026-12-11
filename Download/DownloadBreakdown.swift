import Foundation

/// How the posts in the current download have turned out so far.
struct DownloadBreakdown: Equatable {
    var saved = 0
    var alreadySaved = 0
    var noImages = 0
    var failed = 0
    var inProgress = 0
    var waiting = 0

    init(statuses: some Sequence<LinkStatus>) {
        for status in statuses {
            switch status {
            case .finished(let savedFiles, let existing, _, _, _):
                if savedFiles > 0 {
                    saved += 1
                } else if existing > 0 {
                    alreadySaved += 1
                } else {
                    noImages += 1
                }
            case .noImages: noImages += 1
            case .failed, .cancelled: failed += 1
            case .working: inProgress += 1
            case .pending: waiting += 1
            case .excluded: break
            }
        }
    }
}
