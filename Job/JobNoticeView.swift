import SwiftUI

/// A one-line tip about the open job, with an action when there's something useful to do next.
struct JobNoticeView: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        if let message {
            HStack(spacing: 12) {
                Label(message, systemImage: systemImage)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                if let actionTitle {
                    Button(actionTitle, systemImage: "magnifyingglass", action: scan)
                        .buttonStyle(.bordered)
                        .disabled(session.isRunning)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.cardRadius))
        }
    }

    private var message: String? {
        if let profile = session.profile {
            if let note = profile.accountNote {
                return String(localized: "\(note) Only archived posts are listed.")
            }
            if !profile.scannedArchive {
                return String(localized: "Only posts still on the profile are listed. Scan the archive to find deleted, removed, and hidden ones too.")
            }
            if !profile.includesComments {
                return String(localized: "Images posted in comments aren’t listed yet.")
            }
            return nil
        }

        guard let analysis = session.analysis, !analysis.hosts.isEmpty else { return nil }
        let top = analysis.hosts.prefix(4).map { "\($0.host) (\($0.count.formatted()))" }
        return String(localized: "Links from \(top.formatted(.list(type: .and, width: .short)))")
    }

    private var systemImage: String {
        if session.profile?.accountNote != nil {
            return "exclamationmark.triangle"
        }
        return session.profile == nil ? "globe" : "info.circle"
    }

    private var actionTitle: String? {
        guard let profile = session.profile, profile.accountNote == nil else { return nil }
        if !profile.scannedArchive {
            return String(localized: "Scan for Deleted Posts")
        }
        return profile.includesComments ? nil : String(localized: "Scan Comments")
    }

    private func scan() {
        if session.profile?.scannedArchive == true {
            session.scansComments = true
        }
        session.scanProfileArchive()
    }
}
