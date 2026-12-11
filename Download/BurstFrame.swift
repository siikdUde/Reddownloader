import Foundation

/// One moment of a ``CompletionBurst``: how big the view is, how far the sparks have flown, and how bright the glow is.
struct BurstFrame {
    var scale = 1.0
    /// From 0 to 1; sparks only show in between.
    var spread = 0.0
    var glow = 0.0
}
