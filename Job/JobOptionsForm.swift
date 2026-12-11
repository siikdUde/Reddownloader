import SwiftUI

/// What to download from the open job. App-wide preferences live in Settings.
struct JobOptionsForm: View {
    @Environment(DownloadSession.self) private var session

    var body: some View {
        @Bindable var session = session

        Form {
            if let table = session.table {
                Section("Source") {
                    Picker("Link column", selection: $session.linkColumn) {
                        Text("None").tag(Int?.none)
                        ForEach(table.headers.indices, id: \.self) { index in
                            Text(table.headers[index].isEmpty ? String(localized: "Column \(index + 1)") : table.headers[index])
                                .tag(Int?.some(index))
                        }
                    }
                }
            }

            Section("Media") {
                Picker("Download", selection: $session.options.scope) {
                    ForEach(ExtractionScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                Toggle("Include videos and GIFs", isOn: $session.options.includeVideos)
                if session.profile != nil {
                    Toggle("Include deleted and hidden posts", isOn: $session.options.includeHiddenPosts)
                }
            }

            #if os(macOS)
            Section {
                SettingsLink {
                    Label("More in Settings…", systemImage: "gearshape")
                }
            }
            #endif
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 340)
        #endif
        .disabled(session.isRunning)
    }
}
