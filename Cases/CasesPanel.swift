import SwiftUI

/// Investigation cases: each groups several users with notes and pinned evidence, and compares
/// every member with every other.
struct CasesPanel: View {
    @Environment(DownloadSession.self) private var session
    @State private var selection: InvestigationCase.ID?

    var body: some View {
        let store = session.cases

        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(store.cases) { investigation in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(investigation.name)
                                .bold()
                            Text("\(investigation.members.count) users · \(investigation.evidence.count) pinned")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(investigation.id)
                        .contextMenu {
                            Button("Delete Case", systemImage: "trash", role: .destructive) {
                                if selection == investigation.id { selection = nil }
                                store.delete(investigation.id)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .overlay {
                    if store.cases.isEmpty {
                        ContentUnavailableView("No Cases", systemImage: "briefcase", description: Text("Create a case to group users, notes, and evidence."))
                    }
                }
                Divider()
                Button("New Case", systemImage: "plus", action: newCase)
                    .buttonStyle(.borderless)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 230)

            Divider()

            if let selection, store.cases.contains(where: { $0.id == selection }) {
                CaseDetailView(caseID: selection)
                    .id(selection)
                    .transition(.opacity)
            } else {
                ContentUnavailableView("Choose a Case", systemImage: "briefcase.fill", description: Text("Pick a case on the left, or create one."))
            }
        }
        .animation(Theme.animation, value: selection)
        .onAppear {
            selection = selection ?? store.cases.first?.id
        }
    }

    private func newCase() {
        let members = session.profile.map { [$0.username] } ?? []
        let created = session.cases.create(named: String(localized: "New Case"), members: members)
        selection = created.id
    }
}
