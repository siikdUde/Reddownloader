import Charts
import MapKit
import SwiftUI

/// Reads the EXIF, TIFF, and GPS data embedded in the job's saved images: which cameras and apps
/// made them, when they were really taken, and where. Locations go on a map, and photos whose
/// dates don't fit their posts are flagged.
struct MetadataForensicsPanel: View {
    @Environment(DownloadSession.self) private var session

    @State private var scan: MetadataScan?
    @State private var progress: (done: Int, total: Int)?
    @State private var selectedFile: URL?
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var savedReport: URL?

    var body: some View {
        Group {
            if let scan {
                results(scan)
            } else {
                VStack(spacing: 16) {
                    ProgressView(value: Double(progress?.done ?? 0), total: Double(max(progress?.total ?? 1, 1)))
                        .frame(maxWidth: 320)
                    Text("Reading metadata… \(progress?.done ?? 0) of \(progress?.total ?? 0)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Save CSV", systemImage: "tablecells", action: saveCSV)
                    .disabled(scan?.revealing.isEmpty ?? true)
                Button("Rescan", systemImage: "arrow.clockwise") {
                    Task { await runScan() }
                }
                .disabled(scan == nil)
            }
        }
        .task {
            await runScan()
        }
    }

    // MARK: - Results

    @ViewBuilder
    private func results(_ scan: MetadataScan) -> some View {
        if scan.images.isEmpty {
            ContentUnavailableView("No Images", systemImage: "photo.badge.exclamationmark", description: Text("Download some images for this job, then open Metadata Forensics again."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.cardSpacing) {
                    summary(scan)

                    if scan.revealing.isEmpty {
                        InsightCard(title: "Nothing Embedded", systemImage: "checkmark.shield") {
                            Text("None of the \(scan.images.count) images carry camera, date, or location data. Reddit and most image hosts strip it on upload; originals shared through other sites often keep it.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        if !scan.located.isEmpty {
                            locationCard(scan.located)
                        }
                        if !scan.anomalies.isEmpty {
                            anomaliesCard(scan.anomalies)
                        }
                        HStack(alignment: .top, spacing: Theme.cardSpacing) {
                            rankedCard(title: "Cameras & Phones", systemImage: "camera", entries: scan.devices)
                            rankedCard(title: "Software", systemImage: "app.badge", entries: scan.software)
                        }
                        filesCard(scan.revealing)
                    }

                    if let savedReport {
                        Label("Saved \(savedReport.lastPathComponent)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .padding()
            }
        }
    }

    private func summary(_ scan: MetadataScan) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                StatChip(title: "Images", value: scan.images.count, systemImage: "photo")
                StatChip(title: "With Metadata", value: scan.revealing.count, systemImage: "info.circle", tint: .blue)
                StatChip(title: "With Location", value: scan.located.count, systemImage: "location.fill", tint: .red)
                StatChip(title: "Date Flags", value: scan.anomalies.count, systemImage: "calendar.badge.exclamationmark", tint: .orange)
                StatChip(title: "Devices", value: scan.devices.count, systemImage: "camera", tint: .purple)
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func locationCard(_ located: [ImageMetadata]) -> some View {
        InsightCard(title: "Where Photos Were Taken", systemImage: "map") {
            Text("\(located.count) images still carry GPS coordinates. Select a pin to see the photo.")
                .foregroundStyle(.secondary)

            Map(position: $cameraPosition, selection: $selectedFile) {
                ForEach(located) { image in
                    if let coordinate = image.coordinate {
                        Marker(image.captureDate?.formatted(date: .abbreviated, time: .omitted) ?? image.file.lastPathComponent, systemImage: "camera.fill", coordinate: coordinate)
                            .tint(.red)
                            .tag(image.file)
                    }
                }
            }
            .mapControls {
                #if os(macOS)
                MapZoomStepper()
                #endif
                MapCompass()
                MapScaleView()
            }
            .frame(height: 340)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))

            if let selected = located.first(where: { $0.file == selectedFile }) {
                imageRow(selected, among: located)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Theme.animation, value: selectedFile)
    }

    private func anomaliesCard(_ anomalies: [ImageMetadata]) -> some View {
        InsightCard(title: "Date Mismatches", systemImage: "calendar.badge.exclamationmark") {
            Text("The camera’s date doesn’t fit the post: an old photo shared as new, or metadata that was edited.")
                .foregroundStyle(.secondary)
            ForEach(anomalies) { image in
                imageRow(image, among: anomalies)
            }
        }
    }

    private func rankedCard(title: LocalizedStringKey, systemImage: String, entries: [(name: String, count: Int)]) -> some View {
        InsightCard(title: title, systemImage: systemImage) {
            if entries.isEmpty {
                Text("None recorded.")
                    .foregroundStyle(.secondary)
            } else {
                Chart(entries.prefix(8), id: \.name) { entry in
                    BarMark(x: .value("Images", entry.count), y: .value("Name", entry.name))
                        .foregroundStyle(Color.accentColor.gradient)
                        .annotation(position: .trailing) {
                            Text(entry.count, format: .number)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                }
                .chartXAxis(.hidden)
                .frame(height: Double(min(entries.count, 8)) * 28 + 10)
            }
        }
    }

    private func filesCard(_ revealing: [ImageMetadata]) -> some View {
        InsightCard(title: "Images with Metadata", systemImage: "doc.text.magnifyingglass") {
            ForEach(revealing.prefix(200)) { image in
                imageRow(image, among: revealing)
            }
            if revealing.count > 200 {
                Text("…and \(revealing.count - 200) more. Save the CSV to see them all.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func imageRow(_ image: ImageMetadata, among images: [ImageMetadata]) -> some View {
        Button {
            session.preview(image.file, among: images.map(\.file))
        } label: {
            HStack(spacing: 12) {
                LocalThumbnail(file: image.file, maxPixelSize: 160)
                    .frame(width: 56, height: 56)
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(image.postTitle ?? image.file.lastPathComponent)
                        .lineLimit(1)
                    HStack(spacing: 10) {
                        if let device = image.device {
                            Label(device, systemImage: "camera")
                        }
                        if let software = image.software {
                            Label(software, systemImage: "app.badge")
                        }
                        if let captureDate = image.captureDate {
                            Label(captureDate.formatted(date: .abbreviated, time: .shortened), systemImage: "camera.shutter.button")
                        }
                        if let latitude = image.latitude, let longitude = image.longitude {
                            Label("\(latitude, format: .number.precision(.fractionLength(4))), \(longitude, format: .number.precision(.fractionLength(4)))", systemImage: "location.fill")
                                .foregroundStyle(.red)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    if let anomaly = image.dateAnomaly, let days = image.daysBeforePost {
                        Label {
                            Text("\(String(localized: anomaly.title)) (\(abs(days)) days)")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(FileRevealer.actionTitle, systemImage: "folder") {
                FileRevealer.reveal([image.file])
            }
            if let coordinate = image.coordinate {
                Button("Show on Map", systemImage: "map") {
                    selectedFile = image.file
                    cameraPosition = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 2000, longitudinalMeters: 2000))
                }
            }
        }
    }

    // MARK: - Actions

    private func runScan() async {
        scan = nil
        savedReport = nil
        progress = (0, 0)
        let items = ExportItem.items(from: session)
        let result = await MetadataScan.scan(items) { done, total in
            await MainActor.run {
                progress = (done, total)
            }
        }
        guard !Task.isCancelled else { return }
        withAnimation(Theme.animation) {
            scan = result
        }
        progress = nil
    }

    private func saveCSV() {
        guard let scan, let folder = session.jobFolder else { return }
        let file = folder.appending(path: "Metadata Report.csv")
        do {
            try scan.csv().write(to: file, atomically: true, encoding: .utf8)
            savedReport = file
            FileRevealer.reveal([file])
        } catch {
            session.errorMessage = error.localizedDescription
        }
    }
}
