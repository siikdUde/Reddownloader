import SwiftUI

/// The job's identity and numbers on the left, and the download control on the right.
/// On iPhone the download control moves below the title, where there's room for it.
struct JobHeaderView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        if isCompact {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    JobIcon(isCompact: true)
                    JobTitleView(isCompact: true)
                }
                JobStatsView()
                HStack {
                    OutputFolderButton()
                    Spacer(minLength: 0)
                    DownloadControl()
                }
            }
        } else {
            HStack(alignment: .top, spacing: Theme.cardSpacing) {
                JobIcon(isCompact: false)

                VStack(alignment: .leading, spacing: 10) {
                    JobTitleView(isCompact: false)
                    JobStatsView()
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 10) {
                    DownloadControl()
                    OutputFolderButton()
                }
            }
        }
    }

    private var isCompact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }
}
