import SwiftUI

/// Pins a post to an existing case, or starts a new case with it.
struct AddToCaseMenu: View {
    let link: PostLink

    @Environment(DownloadSession.self) private var session

    var body: some View {
        if let username = session.profile?.username, link.redditPost != nil {
            Menu("Add to Case", systemImage: "briefcase") {
                ForEach(session.cases.cases) { investigation in
                    Button(investigation.name) {
                        session.cases.pin(link, by: username, to: investigation.id)
                    }
                }
                if !session.cases.cases.isEmpty {
                    Divider()
                }
                Button("New Case with This Post", systemImage: "plus") {
                    let created = session.cases.create(named: String(localized: "Case: u/\(username)"), members: [username])
                    session.cases.pin(link, by: username, to: created.id)
                }
            }
        }
    }
}
