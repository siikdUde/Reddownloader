import Foundation

/// How many bytes were saved during one second of a download.
struct ThroughputSample: Identifiable, Equatable {
    let date: Date
    let bytesPerSecond: Double

    var id: Date { date }
}
