import SwiftUI

/// Watchtower's control room: the schedule, a live check in progress, every followed user's
/// status, and a feed of everything that changed, grouped by day.
struct WatchtowerPanel: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        let watchtower = session.watchtower

        HStack(spacing: 0) {
            controls(watchtower)
                .frame(width: 300)
            Divider()
            feed(watchtower)
        }
        .onDisappear {
            watchtower.markAllRead()
        }
    }

    private func controls(_ watchtower: Watchtower) -> some View {
        @Bindable var watchtower = watchtower

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Watching \(session.following.users.count) users", systemImage: "binoculars.fill")
                        .font(.headline)
                    Picker("Check", selection: $watchtower.schedule) {
                        ForEach(WatchSchedule.allCases) { schedule in
                            Text(schedule.title).tag(schedule)
                        }
                    }
                    Toggle("Notify me about changes", isOn: $watchtower.notifies)
                    if let next = watchtower.nextRun, !watchtower.isChecking {
                        Text("Next check \(next, style: .relative)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Text("Checks read each user’s public profile while the app is open, compare it with the last check, and don’t download anything.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if watchtower.isChecking {
                    HStack(spacing: 10) {
                        RadarOrb(stage: .profile, count: 0)
                            .scaleEffect(0.22)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading) {
                            Text("Checking")
                                .bold()
                            Text("u/\(watchtower.currentUser ?? "")")
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                        }
                        Spacer()
                        Button("Stop", systemImage: "stop.fill", action: watchtower.cancel)
                            .labelStyle(.iconOnly)
                    }
                    .padding(10)
                    .background(.tint.opacity(0.1), in: .rect(cornerRadius: Theme.cardRadius))
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                } else {
                    Button("Check Now", systemImage: "antenna.radiowaves.left.and.right", action: watchtower.checkNow)
                        .buttonStyle(.glassProminent)
                        .disabled(session.following.users.isEmpty)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Followed Users")
                        .font(.headline)
                    if session.following.users.isEmpty {
                        Text("Follow users from their profile to watch them here.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(session.following.users) { user in
                        WatchedUserRow(user: user, lastChecked: watchtower.lastChecked[user.id], isChecking: watchtower.currentUser == user.username)
                    }
                }
            }
            .padding()
            .animation(Theme.animation, value: watchtower.isChecking)
        }
    }

    private func feed(_ watchtower: Watchtower) -> some View {
        let days = Dictionary(grouping: watchtower.feed) { Calendar.current.startOfDay(for: $0.date) }

        return VStack(spacing: 0) {
            HStack {
                Text("Changes")
                    .font(.title3)
                    .bold()
                if watchtower.unreadCount > 0 {
                    Text("\(watchtower.unreadCount) new")
                        .font(.caption)
                        .bold()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.red, in: .capsule)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
                Spacer()
                Button("Clear", action: watchtower.clearFeed)
                    .disabled(watchtower.feed.isEmpty)
            }
            .padding()

            if watchtower.feed.isEmpty {
                ContentUnavailableView("No Changes Yet", systemImage: "binoculars", description: Text("When a followed user posts, deletes, or has posts removed, it shows up here."))
            } else {
                List {
                    ForEach(days.keys.sorted(by: >), id: \.self) { day in
                        Section(day.formatted(date: .complete, time: .omitted)) {
                            ForEach(days[day] ?? []) { event in
                                WatchEventRow(event: event)
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .animation(Theme.animation, value: watchtower.feed.count)
            }
        }
    }
}
