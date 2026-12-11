import Foundation
import Observation

/// The Reddit users being followed, kept between launches.
@Observable
final class FollowingList {
    private static let key = "followedUsers"

    private(set) var users: [FollowedUser] {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let users = try? JSONDecoder().decode([FollowedUser].self, from: data) {
            self.users = users
        } else {
            users = []
        }
    }

    func isFollowing(_ username: String) -> Bool {
        users.contains { $0.id == username.lowercased() }
    }

    func toggle(_ username: String) {
        if isFollowing(username) {
            unfollow(username)
        } else {
            users.append(FollowedUser(username: username))
            users.sort { $0.username.localizedStandardCompare($1.username) == .orderedAscending }
        }
    }

    func unfollow(_ username: String) {
        users.removeAll { $0.id == username.lowercased() }
    }

    func remove(at offsets: IndexSet) {
        users = users.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }

    /// Notes that a followed user's posts were just downloaded.
    func recordCheck(of username: String, newFiles: Int) {
        guard let index = users.firstIndex(where: { $0.id == username.lowercased() }) else { return }
        users[index].lastCheckedAt = .now
        users[index].lastNewFiles = newFiles
    }

    private func save() {
        if let data = try? JSONEncoder().encode(users) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
