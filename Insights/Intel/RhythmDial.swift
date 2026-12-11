import SwiftUI

/// A 24-hour clock face with a petal for each hour, longer where the user posts more. The likely
/// sleep window is shaded. Hover or drag around the dial to read any hour.
struct RhythmDial: View {
    let intel: ProfileIntel
    /// Hours to add to UTC to show times in the chosen time zone.
    let offset: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedHour: Int?
    @State private var isRevealed = false
    /// The space the dial has to fill; it draws as the largest circle that fits.
    @State private var size = CGSize.zero

    private static let innerRatio = 0.4
    private static let gap = Angle.degrees(1.2)

    private struct Slot: Identifiable {
        let hour: Int
        let count: Int
        let isQuiet: Bool
        var id: Int { hour }
    }

    /// The 24 hours in the chosen time zone, midnight first.
    private var slots: [Slot] {
        (0..<24).map { localHour in
            let utcHour = ((localHour - offset) % 24 + 24) % 24
            return Slot(hour: localHour, count: intel.hourlyUTC[utcHour], isQuiet: isQuiet(utcHour: utcHour))
        }
    }

    private var maxCount: Int {
        max(intel.hourlyUTC.max() ?? 1, 1)
    }

    var body: some View {
        let slots = slots
        let side = min(size.width, size.height)

        ZStack {
            Circle()
                .stroke(.quaternary, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                .padding(side * 0.04)

            ForEach(slots) { slot in
                petal(for: slot)
            }

            centerLabel(slots: slots)
                .frame(width: side * Self.innerRatio * 1.6)

            hourMarks(side: side)
        }
        .frame(width: side, height: side)
        .contentShape(.circle)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): selectedHour = hour(at: location, side: side)
            case .ended: selectedHour = nil
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { selectedHour = hour(at: $0.location, side: side) }
                .onEnded { _ in selectedHour = nil }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .frame(height: 280)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 1.1, bounce: 0.3).delay(0.1)) {
                isRevealed = true
            }
        }
        .animation(.snappy(duration: 0.2), value: selectedHour)
        .animation(Theme.animation, value: offset)
        .sensoryFeedback(.selection, trigger: selectedHour)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posts by hour of day")
        .accessibilityValue(accessibilitySummary(slots: slots))
    }

    private func petal(for slot: Slot) -> some View {
        let fraction = Double(slot.count) / Double(maxCount)
        let slice = 360.0 / 24
        // Hour 0 sits at the top, so angles start a quarter turn back.
        let start = Angle.degrees(Double(slot.hour) * slice - 90) + Self.gap
        let end = Angle.degrees(Double(slot.hour + 1) * slice - 90) - Self.gap
        let isSelected = selectedHour == slot.hour
        let outer = Self.innerRatio + 0.05 + (0.8 - Self.innerRatio) * fraction * (isRevealed ? 1 : 0)

        return AnnularSector(startAngle: start, endAngle: end, innerRatio: Self.innerRatio, outerRatio: outer + (isSelected ? 0.06 : 0))
            .fill(color(for: slot, fraction: fraction).gradient)
            .opacity(selectedHour == nil || isSelected ? 1 : 0.4)
            .shadow(color: isSelected ? color(for: slot, fraction: 1).opacity(0.6) : .clear, radius: 6)
            // Petals grow one after another around the clock.
            .animation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0.35).delay(Double(slot.hour) * 0.025), value: isRevealed)
    }

    @ViewBuilder
    private func centerLabel(slots: [Slot]) -> some View {
        VStack(spacing: 2) {
            if let selectedHour {
                let slot = slots[selectedHour]
                Text(IntelFormat.hour(slot.hour))
                    .font(.headline)
                Text("\(slot.count) posts")
                    .font(.title3)
                    .bold()
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(slot.count)))
                if slot.isQuiet {
                    Label("Likely asleep", systemImage: "moon.zzz.fill")
                        .font(.caption)
                        .foregroundStyle(.indigo)
                }
            } else if let quiet = intel.quietWindow {
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .foregroundStyle(.indigo)
                    .symbolEffect(.breathe, isActive: !reduceMotion)
                Text("Quiet \(IntelFormat.hour(quiet.startHourUTC + offset))–\(IntelFormat.hour(quiet.startHourUTC + quiet.length + offset))")
                    .font(.caption.weight(.semibold))
                Text("Hover or drag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
    }

    /// Midnight, 6, noon, and 6 marked around the outside, beyond the petals' reach.
    private func hourMarks(side: Double) -> some View {
        ForEach([0, 6, 12, 18], id: \.self) { hour in
            let angle = Double(hour) / 24 * 2 * .pi - .pi / 2
            let radius = side / 2 * 0.95
            Text(IntelFormat.hour(hour))
                .font(.caption)
                .foregroundStyle(.secondary)
                .offset(x: cos(angle) * radius, y: sin(angle) * radius)
        }
        .accessibilityHidden(true)
    }

    /// Which hour's petal is under a point in the dial, measured clockwise from the top.
    private func hour(at location: CGPoint, side: Double) -> Int? {
        let dx = location.x - side / 2
        let dy = location.y - side / 2
        let distance = (dx * dx + dy * dy).squareRoot()
        let radius = side / 2
        guard distance > radius * Self.innerRatio * 0.6, distance < radius * 1.05 else { return nil }
        var degrees = atan2(dy, dx) * 180 / .pi + 90
        if degrees < 0 { degrees += 360 }
        return min(Int(degrees / 15), 23)
    }

    private func color(for slot: Slot, fraction: Double) -> Color {
        slot.isQuiet ? .indigo.opacity(0.35 + 0.5 * fraction) : Theme.redditTint.opacity(0.35 + 0.65 * fraction)
    }

    private func isQuiet(utcHour: Int) -> Bool {
        guard let quiet = intel.quietWindow else { return false }
        return (0..<quiet.length).contains(((utcHour - quiet.startHourUTC) % 24 + 24) % 24)
    }

    private func accessibilitySummary(slots: [Slot]) -> Text {
        guard let busiest = slots.max(by: { $0.count < $1.count }) else { return Text("No posts") }
        if let quiet = intel.quietWindow {
            return Text("Busiest around \(IntelFormat.hour(busiest.hour)). Quiet from \(IntelFormat.hour(quiet.startHourUTC + offset)) to \(IntelFormat.hour(quiet.startHourUTC + quiet.length + offset)).")
        }
        return Text("Busiest around \(IntelFormat.hour(busiest.hour)).")
    }
}

#Preview {
    RhythmDial(intel: ProfileIntel(profile: .sample), offset: -4)
        .padding()
        .frame(width: 360)
}
