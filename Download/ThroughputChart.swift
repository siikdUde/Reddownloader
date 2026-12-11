import Charts
import SwiftUI

/// A live sparkline of download speed. Hover or drag across it to read the speed at any moment.
struct ThroughputChart: View {
    let samples: [ThroughputSample]

    @State private var selectedDate: Date?

    private var selectedSample: ThroughputSample? {
        guard let selectedDate else { return nil }
        return samples.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    var body: some View {
        Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("Time", sample.date), y: .value("Speed", sample.bytesPerSecond))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(colors: [Color.accentColor.opacity(0.45), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom)
                    )

                LineMark(x: .value("Time", sample.date), y: .value("Speed", sample.bytesPerSecond))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .foregroundStyle(Color.accentColor)
            }

            if let selectedSample {
                RuleMark(x: .value("Time", selectedSample.date))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(Int64(selectedSample.bytesPerSecond).formatted(.byteCount(style: .file)))/s")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .glassEffect(.regular, in: .capsule)
                    }

                PointMark(x: .value("Time", selectedSample.date), y: .value("Speed", selectedSample.bytesPerSecond))
                    .symbolSize(50)
                    .foregroundStyle(Color.accentColor)
            } else if let latest = samples.last {
                // A beacon on the newest reading, so it's clear the line is live.
                PointMark(x: .value("Time", latest.date), y: .value("Speed", latest.bytesPerSecond))
                    .symbolSize(30)
                    .foregroundStyle(.white)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: true))
        .chartXSelection(value: $selectedDate)
        .chartPlotStyle { plot in
            plot.padding(.top, 18)
        }
        .animation(Theme.animation, value: samples)
        .accessibilityElement()
        .accessibilityLabel("Download speed")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: Text {
        guard let latest = samples.last else { return Text("No data yet") }
        return Text("\(Int64(latest.bytesPerSecond).formatted(.byteCount(style: .file))) per second")
    }
}

#Preview {
    let start = Date.now
    let samples = (0..<40).map { second in
        ThroughputSample(
            date: start.addingTimeInterval(Double(second)),
            bytesPerSecond: 2_000_000 + 1_500_000 * sin(Double(second) / 4) + Double(second * 30_000)
        )
    }
    ThroughputChart(samples: samples)
        .frame(width: 320, height: 80)
        .padding()
}
