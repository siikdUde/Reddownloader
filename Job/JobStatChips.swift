import SwiftUI

/// The open job's counts, one chip each.
struct JobStatChips: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        if let profile = session.profile {
            StatChip(title: "posts", value: profile.links.count - profile.commentCount, systemImage: "photo.stack")
            StatChip(title: "on profile", value: profile.count(of: .visible), systemImage: "eye", tint: .green)

            if profile.scannedArchive {
                StatChip(title: "hidden", value: profile.count(of: .hidden), systemImage: "eye.slash", tint: .purple)
                StatChip(title: "removed", value: profile.count(of: .removed), systemImage: "shield.slash", tint: .orange)
                StatChip(title: "deleted", value: profile.count(of: .deleted), systemImage: "trash", tint: .red)
            }
            if profile.includesComments {
                StatChip(title: "comments", value: profile.commentCount, systemImage: "text.bubble", tint: .blue)
            }
        } else if let analysis = session.analysis {
            StatChip(title: "rows", value: analysis.rowCount, systemImage: "tablecells")
            StatChip(title: "links", value: analysis.links.count, systemImage: "link", tint: Theme.csvTint)
            StatChip(title: "sites", value: analysis.hosts.count, systemImage: "globe")
            if analysis.duplicateLinks > 0 {
                StatChip(title: "duplicates", value: analysis.duplicateLinks, systemImage: "square.on.square")
            }
            if analysis.rowsWithoutLinks > 0 {
                StatChip(title: "rows without links", value: analysis.rowsWithoutLinks, systemImage: "minus.circle")
            }
        }
    }
}
