import Foundation

/// An opaque sRGB colour, for deriving the brand tokens a theme source
/// doesn't give: the ink on the accent, the accent as ink on the page, and the
/// gradient's far end — the same WCAG maths the web app runs.
struct KitColor: Hashable, Sendable {
    /// Gamma-encoded sRGB components, 0–1.
    var red: Double
    var green: Double
    var blue: Double

    static let white = KitColor(red: 1, green: 1, blue: 1)
    static let black = KitColor(red: 0, green: 0, blue: 0)

    init(red: Double, green: Double, blue: Double) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
    }

    /// `#RRGGBB`.
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }

    /// `red, green, blue` at `alpha`, laid over `background` — a translucent
    /// system colour (secondary label, separator) as it reads on its surface.
    init(red: Double, green: Double, blue: Double, alpha: Double, over background: KitColor) {
        let a = Self.clamp(alpha)
        self.init(
            red: red * a + background.red * (1 - a),
            green: green * a + background.green * (1 - a),
            blue: blue * a + background.blue * (1 - a)
        )
    }

    /// `#rrggbb`, as the server writes brand tokens.
    var hex: String {
        func byte(_ value: Double) -> String {
            String(format: "%02x", Int((value * 255).rounded()))
        }
        return "#" + byte(red) + byte(green) + byte(blue)
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, 1–21.
    func contrast(with other: KitColor) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `amount` of the way to `other`.
    func mixed(with other: KitColor, _ amount: Double) -> KitColor {
        KitColor(
            red: red + (other.red - red) * amount,
            green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }

    /// Whether this reads as a dark surface: white text has at least as much
    /// contrast on it as black (the web's `toneOf`, a
    /// crossover near luminance 0.18).
    var isDark: Bool { contrast(with: .white) >= contrast(with: .black) }

    /// White or black, whichever reads better on this colour — the web's
    /// `--sessions-color-accent-on` rule.
    var ink: KitColor {
        contrast(with: .white) >= contrast(with: .black) ? .white : .black
    }

    /// This colour walked toward black (on light surfaces) or white (on dark
    /// ones) until it reads at `ratio` on every one of `surfaces` — the web's
    /// `accent.text`. Itself where it already does. The walk aims a hair past
    /// `ratio`, so rounding to a hex token can't take it back under.
    func readable(on surfaces: [KitColor], ratio: Double = 4.5) -> KitColor {
        let ratio = ratio + 0.05
        guard let first = surfaces.first else { return self }
        let toward: KitColor = first.isDark ? .white : .black
        var step = 0.0
        var candidate = self
        while step < 1, surfaces.contains(where: { candidate.contrast(with: $0) < ratio }) {
            step += 0.02
            candidate = mixed(with: toward, step)
        }
        return candidate
    }

    private static func clamp(_ value: Double) -> Double {
        min(1, max(0, value.isFinite ? value : 0))
    }
}
