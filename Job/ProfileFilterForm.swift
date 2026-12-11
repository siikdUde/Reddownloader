import SwiftUI

/// Limits a Reddit profile download to a date range and chosen subreddits.
struct ProfileFilterForm: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        @Bindable var session = session
        let subreddits = session.profile?.subreddits ?? []

        Form {
            Section("Dates") {
                Toggle("Only posts from a date range", isOn: $session.options.limitsDates)
                if session.options.limitsDates {
                    DatePicker("From", selection: $session.options.startDate, in: ...session.options.endDate, displayedComponents: .date)
                    DatePicker("To", selection: $session.options.endDate, in: session.options.startDate..., displayedComponents: .date)
                }
            }

            if !subreddits.isEmpty {
                Section {
                    ForEach(subreddits, id: \.self) { subreddit in
                        Toggle("r/\(subreddit)", isOn: $session.options.subreddits[contains: subreddit])
                    }
                } header: {
                    HStack {
                        Text("Subreddits")
                        Spacer()
                        Button("Show All", action: clearSubreddits)
                            .buttonStyle(.borderless)
                            .disabled(session.options.subreddits.isEmpty)
                    }
                } footer: {
                    Text("With none ticked, posts from every subreddit are downloaded.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 340)
        .frame(maxHeight: 520)
        #endif
        .disabled(session.isRunning)
    }

    private func clearSubreddits() {
        session.options.subreddits = []
    }
}
