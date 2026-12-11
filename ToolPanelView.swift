import SwiftUI

/// One tool, shown in the main window beside the sidebar. When the tool can't open yet, it
/// explains what's missing and offers to fix it.
struct ToolPanelView: View {
    let panel: ToolPanel

    @Environment(DownloadSession.self) private var session

    var body: some View {
        NavigationStack {
            Group {
                if session.canOpen(panel) {
                    content
                } else {
                    ToolRequirementView(panel: panel)
                }
            }
            .navigationTitle(Text(panel.title))
            .navigationSubtitle(Text(panel.subtitle))
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Menu {
                        Button(backTitle, systemImage: "chevron.backward") {
                            session.destination = .home
                        }
                        Button("All Tools", systemImage: "square.grid.2x2") {
                            session.destination = .library
                        }
                        Section(String(localized: panel.category.title)) {
                            ForEach(panel.category.tools.filter { $0 != panel }) { other in
                                Button {
                                    session.destination = .tool(other)
                                } label: {
                                    Label(String(localized: other.title), systemImage: other.systemImage)
                                }
                            }
                        }
                    } label: {
                        Label(String(localized: panel.category.title), systemImage: panel.category.systemImage)
                    } primaryAction: {
                        session.destination = .home
                    }
                    .help("Click to go back; hold for related tools")
                }
            }
        }
    }

    private var backTitle: String {
        session.hasJob ? String(localized: "Back to \(session.jobTitle)") : String(localized: "Back to Start")
    }

    @ViewBuilder
    private var content: some View {
        switch panel {
        case .analyst: AnalystPanel()
        case .changes: ChangeMonitorPanel()
        case .similarImages: SimilarImagesPanel()
        case .visualLab: VisualLabPanel()
        case .network: CommunityNetworkPanel()
        case .gallery: GalleryPanel()
        case .timeMachine: TimeMachinePanel()
        case .language: LanguageTonePanel()
        case .export: ExportCenterPanel()
        case .organizer: OrganizerPanel()
        case .watchtower: WatchtowerPanel()
        case .cases: CasesPanel()
        case .library: LibrarySearchPanel()
        case .metadata: MetadataForensicsPanel()
        case .converter: MediaConverterPanel()
        case .videoFrames: VideoFramesPanel()
        case .forecast: PostingForecastPanel()
        case .subreddits: SubredditExplorerPanel()
        case .textFinder: TextFinderPanel()
        case .reverseSearch: ReverseSearchPanel()
        case .linkHealth: LinkHealthPanel()
        case .tamper: TamperAnalysisPanel()
        case .redaction: RedactionStudioPanel()
        case .evidence: EvidencePackagePanel()
        case .renamer: BatchRenamerPanel()
        case .collections: CollectionsPanel()
        case .storage: StorageCleanupPanel()
        case .transcriber: TranscriberPanel()
        case .videoToolkit: VideoToolkitPanel()
        case .collage: CollagePanel()
        case .commentExplorer: CommentExplorerPanel()
        case .threadReader: ThreadReaderPanel()
        case .wayback: WaybackRecoveryPanel()
        case .coordination: CoordinationPanel()
        case .dashboard: AccountDashboardPanel()
        case .domains: DomainIntelPanel()
        case .narratives: NarrativeTrackerPanel()
        case .researchLog: ResearchLogPanel()
        case .networkExport: NetworkExportPanel()
        case .translator: TranslatorPanel()
        case .communityRecon: CommunityReconPanel()
        case .archiveSearch: ArchiveSearchPanel()
        case .eventCorrelation: EventCorrelationPanel()
        case .investigationReport: InvestigationReportPanel()
        case .canvas: InvestigationCanvasPanel()
        case .stylometry: StylometryPanel()
        case .scorecard: ScorecardPanel()
        case .masterTimeline: MasterTimelinePanel()
        case .topicMap: TopicMapPanel()
        case .keywordMonitor: KeywordMonitorPanel()
        case .accountLookup: AccountLookupPanel()
        case .editRecovery: EditRecoveryPanel()
        case .trends: RedditTrendsPanel()
        case .usernameSweep: UsernameSweepPanel()
        }
    }
}
