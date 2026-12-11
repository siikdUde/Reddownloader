import Foundation

/// The app's tool panels, each opened from the Tools menu or the command palette.
enum ToolPanel: String, CaseIterable, Identifiable {
    case analyst
    case changes
    case similarImages
    case visualLab
    case network
    case gallery
    case timeMachine
    case language
    case export
    case organizer
    case watchtower
    case cases
    case library
    case metadata
    case converter
    case videoFrames
    case forecast
    case subreddits
    case textFinder
    case reverseSearch
    case linkHealth
    case tamper
    case redaction
    case evidence
    case renamer
    case collections
    case storage
    case transcriber
    case videoToolkit
    case collage
    case commentExplorer
    case threadReader
    case wayback
    case coordination
    case dashboard
    case domains
    case narratives
    case researchLog
    case networkExport
    case translator
    case communityRecon
    case archiveSearch
    case eventCorrelation
    case investigationReport
    case canvas
    case stylometry
    case scorecard
    case masterTimeline
    case topicMap
    case keywordMonitor
    case accountLookup
    case editRecovery
    case trends
    case usernameSweep

    /// Where one tool leaves a username for another it opens, e.g. Account Lookup handing an
    /// account to Username Sweep. The receiving tool reads it once and clears it.
    static let usernameHandoffKey = "toolPanel.usernameHandoff"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .analyst: "AI Analyst"
        case .changes: "Change Monitor"
        case .similarImages: "Similar Images"
        case .visualLab: "Visual Lab"
        case .network: "Community Network"
        case .gallery: "Gallery"
        case .timeMachine: "Time Machine"
        case .language: "Language & Tone"
        case .export: "Export Center"
        case .organizer: "Organizer"
        case .watchtower: "Watchtower"
        case .cases: "Cases"
        case .library: "Library Search"
        case .metadata: "Metadata Forensics"
        case .converter: "Media Converter"
        case .videoFrames: "Video Frames"
        case .forecast: "Posting Forecast"
        case .subreddits: "Subreddit Explorer"
        case .textFinder: "Text Finder"
        case .reverseSearch: "Reverse Image Search"
        case .linkHealth: "Link Health"
        case .tamper: "Tamper Analysis"
        case .redaction: "Redaction Studio"
        case .evidence: "Evidence Package"
        case .renamer: "Batch Renamer"
        case .collections: "Collections & Tags"
        case .storage: "Storage & Cleanup"
        case .transcriber: "Video Transcriber"
        case .videoToolkit: "Video Toolkit"
        case .collage: "Collage & Storyboard"
        case .commentExplorer: "Comment Explorer"
        case .threadReader: "Thread Reader"
        case .wayback: "Web Archive Recovery"
        case .coordination: "Coordination Detector"
        case .dashboard: "Account Dashboard"
        case .domains: "Domain Intelligence"
        case .narratives: "Narrative Tracker"
        case .researchLog: "Research Log"
        case .networkExport: "Network Export"
        case .translator: "Translator"
        case .communityRecon: "Community Recon"
        case .archiveSearch: "Archive Search"
        case .eventCorrelation: "Event Correlation"
        case .investigationReport: "Investigation Report"
        case .canvas: "Investigation Canvas"
        case .stylometry: "Stylometry Lab"
        case .scorecard: "Inauthenticity Scorecard"
        case .masterTimeline: "Master Timeline"
        case .topicMap: "Topic Map"
        case .keywordMonitor: "Keyword Monitor"
        case .accountLookup: "Account Lookup"
        case .editRecovery: "Deleted & Edited"
        case .trends: "Reddit Trends"
        case .usernameSweep: "Username Sweep"
        }
    }

    var subtitle: LocalizedStringResource {
        switch self {
        case .analyst: "Ask a local AI anything about this profile"
        case .changes: "What’s new, gone, or taken down since last time"
        case .similarImages: "Find near-duplicates and reposts in the downloads"
        case .visualLab: "Search pictures by color, content, and look-alikes"
        case .network: "How the user’s communities connect"
        case .gallery: "Browse the downloaded media full size"
        case .timeMachine: "Replay the account month by month"
        case .language: "Mood, languages, and writing style of titles"
        case .export: "Offline HTML gallery, CSV, and JSON"
        case .organizer: "Arrange files by community, year, or status"
        case .watchtower: "Automatic checks on followed users, with alerts"
        case .cases: "Group users into investigations with notes and evidence"
        case .library: "Search posts across every user you’ve opened"
        case .metadata: "Cameras, capture dates, and GPS hidden in the images"
        case .converter: "Convert, shrink, and strip metadata from images"
        case .videoFrames: "Contact sheets and stills from downloaded videos"
        case .forecast: "When the user is likely to post next"
        case .subreddits: "Drill into every community they post in"
        case .textFinder: "Read text in images and pull out links and handles"
        case .reverseSearch: "Find where else the images appear online"
        case .linkHealth: "Which links are still online and which are gone"
        case .tamper: "Error levels, noise, and other signs of editing"
        case .redaction: "Blur faces, text, and areas before sharing"
        case .evidence: "Fingerprint, seal, and verify the downloads"
        case .renamer: "Readable file names from a template"
        case .collections: "Tag, rate, and annotate posts"
        case .storage: "Disk use per user and duplicate files"
        case .transcriber: "Searchable, timestamped transcripts of what’s said"
        case .videoToolkit: "Trim clips; export video, audio, or GIF"
        case .collage: "Grids, mosaics, and captioned storyboards"
        case .commentExplorer: "Full archived comment history, including deleted"
        case .threadReader: "Rebuild whole conversations from the archive"
        case .wayback: "Search five web archives and recover lost media"
        case .coordination: "Accounts posting the same things in sync"
        case .dashboard: "Every saved account side by side"
        case .domains: "Outside sites they link to, with registration records"
        case .narratives: "How terms and talking points spread across accounts"
        case .researchLog: "Timestamped methodology notes with archived sources"
        case .networkExport: "Account–community graph for Gephi and Cytoscape"
        case .translator: "Translate titles and image text on device"
        case .communityRecon: "Research a whole subreddit: drivers, removals, sites"
        case .archiveSearch: "Full-text search of archived posts and comments"
        case .eventCorrelation: "Did activity change around real-world events?"
        case .investigationReport: "One comprehensive HTML or PDF report on the account"
        case .canvas: "Link-analysis board: expand accounts into their connections"
        case .stylometry: "Compare writing style across accounts for shared authorship"
        case .scorecard: "Explainable bot and spam scores for every saved account"
        case .masterTimeline: "Posts, comments, takedowns, notes, and events on one zoomable timeline"
        case .topicMap: "What they talk about, clustered by meaning, with mood over time"
        case .keywordMonitor: "Watch subreddits for terms, with background alerts"
        case .accountLookup: "Live karma, age, verified email, and suspension or shadowban status"
        case .editRecovery: "Recover deleted posts and see exactly what was edited"
        case .trends: "How often terms come up over time, and who drives them"
        case .usernameSweep: "Where else the username is registered, across 36 sites"
        }
    }

    var systemImage: String {
        switch self {
        case .analyst: "bubble.left.and.text.bubble.right"
        case .changes: "arrow.triangle.2.circlepath"
        case .similarImages: "square.on.square.squareshape.controlhandles"
        case .visualLab: "camera.filters"
        case .network: "point.3.filled.connected.trianglepath.dotted"
        case .gallery: "photo.on.rectangle.angled"
        case .timeMachine: "clock.arrow.trianglehead.counterclockwise.rotate.90"
        case .language: "text.quote"
        case .export: "square.and.arrow.up.on.square"
        case .organizer: "folder.badge.gearshape"
        case .watchtower: "binoculars"
        case .cases: "briefcase"
        case .library: "books.vertical"
        case .metadata: "location.viewfinder"
        case .converter: "photo.badge.arrow.down"
        case .videoFrames: "film.stack"
        case .forecast: "chart.line.uptrend.xyaxis"
        case .subreddits: "list.bullet.rectangle.portrait"
        case .textFinder: "text.viewfinder"
        case .reverseSearch: "photo.badge.magnifyingglass"
        case .linkHealth: "stethoscope"
        case .tamper: "wand.and.rays"
        case .redaction: "eye.slash"
        case .evidence: "checkmark.seal"
        case .renamer: "character.cursor.ibeam"
        case .collections: "tag"
        case .storage: "externaldrive"
        case .transcriber: "waveform.and.mic"
        case .videoToolkit: "scissors"
        case .collage: "rectangle.3.group"
        case .commentExplorer: "text.bubble"
        case .threadReader: "bubble.left.and.bubble.right"
        case .wayback: "building.columns"
        case .coordination: "point.3.connected.trianglepath.dotted"
        case .dashboard: "tablecells"
        case .domains: "globe"
        case .narratives: "text.magnifyingglass"
        case .researchLog: "book.closed"
        case .networkExport: "point.3.filled.connected.trianglepath.dotted"
        case .translator: "translate"
        case .communityRecon: "person.3.sequence"
        case .archiveSearch: "doc.text.magnifyingglass"
        case .eventCorrelation: "calendar.badge.clock"
        case .investigationReport: "doc.richtext"
        case .canvas: "point.3.connected.trianglepath.dotted"
        case .stylometry: "signature"
        case .scorecard: "gauge.with.needle"
        case .masterTimeline: "calendar.day.timeline.left"
        case .topicMap: "circle.hexagongrid"
        case .keywordMonitor: "dot.radiowaves.left.and.right"
        case .accountLookup: "person.text.rectangle"
        case .editRecovery: "eraser.line.dashed"
        case .trends: "chart.line.uptrend.xyaxis.circle"
        case .usernameSweep: "person.badge.key"
        }
    }

    /// What a panel needs before it can open.
    enum Requirement {
        /// An open Reddit profile.
        case profile
        /// An open job whose files can be looked at.
        case files
        /// Nothing; the panel works across every user.
        case none
    }

    var requirement: Requirement {
        switch self {
        case .analyst, .changes, .network, .timeMachine, .language, .forecast, .subreddits, .commentExplorer, .threadReader, .translator,
             .eventCorrelation, .investigationReport, .masterTimeline, .topicMap: .profile
        case .similarImages, .visualLab, .gallery, .export, .organizer, .metadata, .converter, .videoFrames,
             .textFinder, .reverseSearch, .linkHealth, .tamper, .redaction, .evidence, .renamer, .collections,
             .transcriber, .videoToolkit, .collage, .wayback, .domains: .files
        case .watchtower, .cases, .library, .storage, .coordination, .dashboard, .narratives, .researchLog, .networkExport,
             .communityRecon, .archiveSearch, .canvas, .stylometry, .scorecard, .keywordMonitor,
             .accountLookup, .editRecovery, .trends, .usernameSweep: .none
        }
    }

    /// The Tools menu's sections.
    enum Category: CaseIterable, Identifiable {
        case profile
        case media
        case forensics
        case osint
        case organize
        case monitor

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .profile: "Profile Analysis"
            case .media: "Media"
            case .forensics: "Forensics"
            case .osint: "OSINT Research"
            case .organize: "Organize & Export"
            case .monitor: "Monitoring & Cases"
            }
        }
    }

    var category: Category {
        switch self {
        case .analyst, .network, .timeMachine, .language, .forecast, .subreddits: .profile
        case .similarImages, .visualLab, .gallery, .converter, .videoFrames, .redaction, .transcriber, .videoToolkit, .collage: .media
        case .metadata, .textFinder, .reverseSearch, .linkHealth, .tamper: .forensics
        case .export, .organizer, .evidence, .renamer, .collections, .storage, .library: .organize
        case .commentExplorer, .threadReader, .wayback, .coordination, .dashboard, .domains, .narratives, .researchLog, .networkExport, .translator,
             .communityRecon, .archiveSearch, .eventCorrelation, .investigationReport,
             .canvas, .stylometry, .scorecard, .masterTimeline, .topicMap, .keywordMonitor,
             .accountLookup, .editRecovery, .trends, .usernameSweep: .osint
        case .changes, .watchtower, .cases: .monitor
        }
    }
}
