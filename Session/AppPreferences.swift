import Foundation

/// `@AppStorage` keys and defaults for display preferences that don't affect how files are downloaded.
nonisolated enum AppPreferences {
    /// An ``IntelTimeZone`` raw value.
    static let intelTimeZoneKey = "intelTimeZone"
    static let keywordCountKey = "intelKeywordCount"
    static let keywordCountDefault = 30

    /// Particles, glows, and the drifting background on the loading screen.
    static let ambientEffectsKey = "ambientEffects"
    /// Sparks when a whole download finishes.
    static let celebratesKey = "celebratesFinishedDownloads"
    /// The racing border and flash on post cards as they download.
    static let cardEffectsKey = "cardDownloadEffects"
    /// Cards that tilt toward the pointer on the welcome screen and in Insights.
    static let tiltEffectsKey = "tiltEffects"

    /// An ``AIProvider`` raw value.
    static let aiProviderKey = "aiProvider"
    /// The Ollama server's address and the model chosen there.
    static let ollamaServerKey = "ollamaServer"
    static let ollamaModelKey = "ollamaModel"
}
