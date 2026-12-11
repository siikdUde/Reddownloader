import SwiftUI

/// One case: its members, how alike they are, their activity on one timeline, pinned evidence,
/// and notes. Edits are saved as they're made.
struct CaseDetailView: View {
    let caseID: InvestigationCase.ID

    @Environment(DownloadSession.self) private var session
    @State private var draft: InvestigationCase?
    @State private var tab = CaseTab.members
    @State private var signatures: [AccountSignature] = []
    @State private var knownUsers: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            if let draft {
                header(draft)
                Divider()
                content(draft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            draft = session.cases.cases.first { $0.id == caseID }
            knownUsers = await SnapshotStore.all().map { $0.username.lowercased() }
        }
        .task(id: draft?.members) {
            signatures = await Self.signatures(for: draft?.members ?? [])
        }
        .onChange(of: draft) { _, updated in
            if let updated {
                session.cases.update(updated)
            }
        }
    }

    private func header(_ draft: InvestigationCase) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Case name", text: projectedName)
                .font(.title2)
                .bold()
                .textFieldStyle(.plain)
            Picker("Section", selection: $tab) {
                ForEach(CaseTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.systemImage).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding()
    }

    /// The draft's name as a binding, for the title field.
    private var projectedName: Binding<String> {
        Binding($draft)?.name ?? .constant("")
    }

    @ViewBuilder
    private func content(_ draft: InvestigationCase) -> some View {
        switch tab {
        case .members:
            CaseMembersView(members: draft.members, signatures: signatures, knownUsers: knownUsers, add: addMember, remove: removeMember)
        case .matrix:
            LikenessMatrix(signatures: signatures)
        case .timeline:
            CaseTimelineView(signatures: signatures)
        case .evidence:
            CaseEvidenceView(evidence: Binding($draft)?.evidence ?? .constant([]))
        case .notes:
            TextEditor(text: Binding($draft)?.notes ?? .constant(""))
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding()
                .overlay(alignment: .topLeading) {
                    if draft.notes.isEmpty {
                        Text("Write notes about this case: what you’re looking for, what you found, and what to check next.")
                            .foregroundStyle(.tertiary)
                            .padding(22)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    private func addMember(_ username: String) {
        guard let name = RedditProfileReader.username(from: username)?.lowercased(), draft?.members.contains(name) == false else { return }
        draft?.members.append(name)
    }

    private func removeMember(_ username: String) {
        draft?.members.removeAll { $0 == username }
    }

    @concurrent
    private static func signatures(for members: [String]) async -> [AccountSignature] {
        members.compactMap { SnapshotStore.load($0).map(AccountSignature.init(snapshot:)) }
    }
}
