import Foundation

/// What a Reddit user's download folder is called inside the output folder.
nonisolated enum ProfileFolderStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Just the username, e.g. `spez`.
    case username
    /// The username after `u_`, e.g. `u_spez`, as earlier versions named folders.
    case prefixed

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .username: "Username"
        case .prefixed: "u_username"
        }
    }

    func folderName(for username: String) -> String {
        switch self {
        case .username: FolderNaming.sanitize(username)
        case .prefixed: "u_" + FolderNaming.sanitize(username)
        }
    }
}
