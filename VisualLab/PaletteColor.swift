import SwiftUI

/// One color in an image's palette, with how much of the image it covers.
nonisolated struct PaletteColor: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    /// The share of the image in this color, from 0 to 1.
    let weight: Double

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    var hex: String {
        let value = [red, green, blue].map { component -> String in
            let byte = Int((component * 255).rounded())
            let hex = String(byte, radix: 16, uppercase: true)
            return byte < 16 ? "0" + hex : hex
        }
        return "#" + value.joined()
    }

    /// Hue, saturation, and brightness, each from 0 to 1.
    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let delta = maximum - minimum
        var hue = 0.0
        if delta > 0 {
            if maximum == red {
                hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if maximum == green {
                hue = (blue - red) / delta + 2
            } else {
                hue = (red - green) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (hue, maximum == 0 ? 0 : delta / maximum, maximum)
    }

    /// Which swatch in the color filter this color belongs to.
    var family: ColorFamily {
        let (hue, saturation, brightness) = hsb
        if brightness < 0.18 { return .black }
        if saturation < 0.15 { return brightness > 0.8 ? .white : .gray }
        return ColorFamily.hue(hue)
    }
}
