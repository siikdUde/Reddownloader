import SwiftUI

/// Quick filters on the left; post filters, options, and the grid/table switch on the right.
struct FilterBar: View {
    @Environment(DownloadSession.self) private var session
    @Binding var filter: LinkFilter
    @Binding var layout: LinkLayout
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        let filters = LinkFilter.available(forProfile: session.profile != nil, hasInsights: session.smartSearch.hasInsights)

        HStack(spacing: 10) {
            // A segmented control when it fits, otherwise a compact menu.
            ViewThatFits(in: .horizontal) {
                Picker("Show", selection: $filter) {
                    ForEach(filters) { option in
                        Text("\(Text(option.title)) \(count(for: option))").tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()

                Picker("Show", selection: $filter) {
                    ForEach(filters) { option in
                        Label("\(Text(option.title)) (\(count(for: option)))", systemImage: option.systemImage).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            .labelsHidden()

            Spacer(minLength: 0)

            Group {
                if session.profile != nil {
                    ProfileFilterButton()
                }
                InsightsButton()
                ToolsMenu()
                JobOptionsButton()
            }
            #if os(iOS)
            // The filters and options buttons only fit beside the other controls as icons on iPhone.
            .labelStyle(AdaptiveLabelStyle(showsIconOnly: horizontalSizeClass == .compact))
            #endif

            Picker("Layout", selection: $layout) {
                ForEach(LinkLayout.allCases) { option in
                    Label(option.title, systemImage: option.systemImage).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .fixedSize()
            .help("Show posts as a grid or a table")
        }
        .animation(Theme.animation, value: filter)
    }

    private func count(for option: LinkFilter) -> Int {
        session.links.count { option.matches($0, status: session.displayStatus(for: $0), insight: session.smartSearch.insight(for: $0.id)) }
    }
}
