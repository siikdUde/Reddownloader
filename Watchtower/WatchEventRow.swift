import SwiftUI

/// One change in the Watchtower feed, with a few example titles and a button to open the user.
struct WatchEventRow: View {
    let event: WatchEvent

    @Environment(DownloadSession.self) private var session

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.systemImage)
                .font(.title3)
                .foregroundStyle(event.tint)
                .symbolEffect(.bounce, value: event.isRead)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("u/\(event.username)")
                        .bold()
                    Text(event.title)
                    if !event.isRead {
                        Circle()
                            .fill(.tint)
                            .frame(width: 7, height: 7)
                            .accessibilityLabel("New")
                    }
                }
                ForEach(event.samples, id: \.self) { sample in
                    Text(sample)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(event.date, format: .dateTime.hour().minute())
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            if event.kind != .failed {
                Button("Open", systemImage: "arrow.up.forward.circle") {
                    session.activePanel = nil
                    session.openProfiles(event.username)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Open u/\(event.username)")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
