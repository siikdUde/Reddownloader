import SwiftUI

/// The job's counts as a wrapping row of chips, or one scrolling row on iPhone to save height.
struct JobStatsView: View {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    JobStatChips()
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        } else {
            FlowLayout(spacing: 8) {
                JobStatChips()
            }
        }
        #else
        FlowLayout(spacing: 8) {
            JobStatChips()
        }
        #endif
    }
}
