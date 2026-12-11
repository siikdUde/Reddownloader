import SwiftUI

/// Opens the options that apply to the open job.
struct JobOptionsButton: View {
    @State private var isShowingOptions = false

    var body: some View {
        Button("Options", systemImage: "slider.horizontal.3", action: show)
            .buttonStyle(.glass)
            .help("What to download from this job")
            .popover(isPresented: $isShowingOptions, arrowEdge: .bottom) {
                JobOptionsForm()
                    .presentationDetents([.medium, .large])
                    .presentationCompactAdaptation(.sheet)
            }
    }

    private func show() {
        isShowingOptions = true
    }
}
