import SwiftUI

/// A tinted symbol for the open job: a person for Reddit users, a table for CSV files.
struct JobIcon: View {
    @Environment(DownloadSession.self) private var session
    let isCompact: Bool

    var body: some View {
        let tint = session.profile != nil ? Theme.redditTint : Theme.csvTint

        Image(systemName: session.profile != nil ? "person.crop.circle.fill" : "tablecells.fill")
            .font(isCompact ? .title : .largeTitle)
            .foregroundStyle(tint)
            .frame(width: Theme.iconWellSize, height: Theme.iconWellSize)
            .background(tint.opacity(0.15), in: .circle)
            .accessibilityHidden(true)
    }
}
