import SwiftUI

/// The users in a case, each with their headline numbers, plus ways to add more: by name, or
/// from users opened before.
struct CaseMembersView: View {
    let members: [String]
    let signatures: [AccountSignature]
    let knownUsers: [String]
    let add: (String) -> Void
    let remove: (String) -> Void

    @Environment(DownloadSession.self) private var session
    @State private var newMember = ""

    private var suggestions: [String] {
        knownUsers.filter { !members.contains($0) }.prefix(16).map(\.self)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                HStack {
                    TextField("Add a user by name", text: $newMember)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addTyped)
                    Button("Add", systemImage: "person.badge.plus", action: addTyped)
                        .disabled(newMember.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                if !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Opened before")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(suggestions, id: \.self) { name in
                                Button("u/\(name)", systemImage: "plus") {
                                    add(name)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                    ForEach(members, id: \.self) { member in
                        memberCard(member, signature: signatures.first { $0.username == member })
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.4, bounce: 0.25), value: members)
            }
            .padding()
        }
    }

    private func memberCard(_ member: String, signature: AccountSignature?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(member.prefix(1).uppercased())
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.redditTint.gradient, in: .circle)
                Text("u/\(member)")
                    .bold()
                    .lineLimit(1)
                Spacer()
                Menu("Options", systemImage: "ellipsis.circle") {
                    Button("Open User", systemImage: "arrow.up.forward.circle") {
                        session.activePanel = nil
                        session.openProfiles(member)
                    }
                    Button("Remove from Case", systemImage: "minus.circle", role: .destructive) {
                        remove(member)
                    }
                }
                .labelStyle(.iconOnly)
                .menuStyle(.button)
                .buttonStyle(.borderless)
            }
            if let signature {
                Text("\(signature.postCount) posts · \(signature.communities.count) communities")
                    .font(.callout)
                if let first = signature.firstSeen, let last = signature.lastSeen {
                    Text("\(IntelFormat.day(first)) – \(IntelFormat.day(last))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let offset = signature.estimatedOffset {
                    Label(IntelFormat.offset(offset), systemImage: "globe")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Not opened yet. Open this user once to include them in comparisons.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(Theme.cardPadding)
        .background(.quinary, in: .rect(cornerRadius: Theme.cardRadius))
        .pointerTilt(maxDegrees: 4, cornerRadius: Theme.cardRadius)
    }

    private func addTyped() {
        add(newMember)
        newMember = ""
    }
}
