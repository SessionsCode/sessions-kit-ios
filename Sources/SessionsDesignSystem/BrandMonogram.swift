import Foundation

/// The fill behind a business's default mark — its initials, drawn wherever
/// it hasn't uploaded an icon. A faithful port of the web's
/// `brandMonogramFill` and the colour primitives it leans on, so every
/// client paints
/// the same stops and the same ink for the same brand.
///
/// The fill is the brand gradient (from → the sRGB midpoint at `balance%` →
/// to, at `angle`). The ink is white or near-black, whichever holds up better
/// across the whole gradient, and it clears ``contrastFloor`` on every point
/// of it; stops that fail are walked in OKLCH lightness (hue held) only as
/// far as they have to move.
///
/// Pure and Foundation-only, so it is unit-testable against the web's golden
/// vectors.
public struct BrandMonogram: Sendable, Hashable {
    public struct Stop: Sendable, Hashable {
        /// `#rrggbb`, lowercase.
        public let hex: String
        /// Position along the gradient line, 0–1.
        public let offset: Double
    }

    /// Paint-order stops. One stop is a solid fill.
    public let stops: [Stop]
    /// CSS `linear-gradient` angle in degrees (0 = up, clockwise).
    public let angle: Double
    /// Initials colour, `#rrggbb`.
    public let ink: String

    /// Light monogram ink.
    public static let inkLight = "#ffffff"
    /// Dark monogram ink — the near-black the web uses on a light swatch.
    public static let inkDark = "#111114"
    /// WCAG AA for normal-size text.
    public static let contrastFloor = 4.5

    static let defaultBalance = 50.0
    static let defaultAngle = 135.0
    static let samplesPerSegment = 16

    /// The monogram fill for a brand gradient, or `nil` when `fromHex` can't
    /// be parsed.
    public init?(
        fromHex: String,
        toHex: String? = nil,
        balance: Double? = nil,
        angle: Double? = nil
    ) {
        guard let from = MonogramColor.parseHex(fromHex) else { return nil }
        let to = toHex.flatMap(MonogramColor.parseHex)
        let angle = Self.clamp(angle ?? Self.defaultAngle, 0, 360)
        let balance = Self.clamp(balance ?? Self.defaultBalance, 0, 100)

        let offsets: [Double] = to == nil ? [0] : [0, balance / 100, 1]
        let initial: [MonogramColor.Rgb] = to.map { [from, MonogramColor.mix(from, $0, 0.5), $0] } ?? [from]

        let light = MonogramColor.parseHex(Self.inkLight)!
        let dark = MonogramColor.parseHex(Self.inkDark)!
        let useLight = Self.worstContrast(initial, light) >= Self.worstContrast(initial, dark)
        let ink = useLight ? light : dark

        let adjusted = Self.legibleStops(initial, ink: ink, bound: useLight ? 0 : 1)
        self.stops = zip(adjusted, offsets).map { Stop(hex: MonogramColor.hex($0), offset: $1) }
        self.angle = angle
        self.ink = useLight ? Self.inkLight : Self.inkDark
    }

    private static func legibleStops(
        _ stops: [MonogramColor.Rgb],
        ink: MonogramColor.Rgb,
        bound: Double
    ) -> [MonogramColor.Rgb] {
        if worstContrast(stops, ink) >= contrastFloor { return stops }
        var floor = contrastFloor
        var adjusted = stops
        for _ in 0..<8 {
            adjusted = stops.map { stop in
                if MonogramColor.contrast(stop, ink) >= floor { return stop }
                guard let oklch = MonogramColor.hexToOklch(MonogramColor.hex(stop)) else { return stop }
                return MonogramColor.oklchToRgb(
                    MonogramColor.searchLightness(oklch, against: ink, floor: floor, bound: bound)
                )
            }
            if worstContrast(adjusted, ink) >= contrastFloor { break }
            floor += 0.5
        }
        return adjusted
    }

    /// The lowest contrast `ink` has against any point of the gradient,
    /// interpolated per channel in gamma-encoded sRGB the way CSS paints it.
    static func worstContrast(_ stops: [MonogramColor.Rgb], _ ink: MonogramColor.Rgb) -> Double {
        var worst = Double.infinity
        for index in stops.indices {
            let start = stops[index]
            guard index + 1 < stops.count else {
                worst = min(worst, MonogramColor.contrast(start, ink))
                continue
            }
            let end = stops[index + 1]
            for step in 0..<samplesPerSegment {
                let point = MonogramColor.mix(end, start, Double(step) / Double(samplesPerSegment))
                worst = min(worst, MonogramColor.contrast(point, ink))
            }
        }
        return worst
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        max(lower, min(upper, value))
    }
}

/// The web's colour math, kept operation-for-operation
/// so results match the web to the bit.
enum MonogramColor {
    struct Rgb: Hashable {
        var red: Int
        var green: Int
        var blue: Int
    }

    struct Oklch: Hashable {
        var lightness: Double
        var chroma: Double
        var hue: Double
    }

    /// JavaScript's `Math.round`: nearest integer, ties toward +∞.
    static func jsRound(_ value: Double) -> Double {
        let floor = value.rounded(.down)
        return value - floor >= 0.5 ? floor + 1 : floor
    }

    static func round(_ value: Double, _ decimals: Int) -> Double {
        let factor = pow(10.0, Double(decimals))
        return jsRound(value * factor) / factor
    }

    static func parseHex(_ input: String) -> Rgb? {
        var hex = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let value = Int(hex, radix: 16) else { return nil }
        return Rgb(red: (value >> 16) & 0xff, green: (value >> 8) & 0xff, blue: value & 0xff)
    }

    static func hex(_ rgb: Rgb) -> String {
        String(format: "#%02x%02x%02x", rgb.red, rgb.green, rgb.blue)
    }

    static func mix(_ a: Rgb, _ b: Rgb, _ amount: Double) -> Rgb {
        let share = max(0, min(1, amount))
        func channel(_ x: Int, _ y: Int) -> Int {
            Int(jsRound(Double(x) * share + Double(y) * (1 - share)))
        }
        return Rgb(red: channel(a.red, b.red), green: channel(a.green, b.green), blue: channel(a.blue, b.blue))
    }

    /// WCAG 2.x relative luminance (0.03928 threshold, as the web uses).
    static func relativeLuminance(_ rgb: Rgb) -> Double {
        func channel(_ value: Int) -> Double {
            let c = Double(value) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.red) + 0.7152 * channel(rgb.green) + 0.0722 * channel(rgb.blue)
    }

    static func contrast(_ a: Rgb, _ b: Rgb) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func linearChannels(_ oklch: Oklch) -> (Double, Double, Double) {
        let hueRadians = (oklch.hue * Double.pi) / 180
        let labA = oklch.chroma * cos(hueRadians)
        let labB = oklch.chroma * sin(hueRadians)

        let l_ = oklch.lightness + 0.3963377774 * labA + 0.2158037573 * labB
        let m_ = oklch.lightness - 0.1055613458 * labA - 0.0638541728 * labB
        let s_ = oklch.lightness - 0.0894841775 * labA - 1.291485548 * labB

        let lCubed = l_ * l_ * l_
        let mCubed = m_ * m_ * m_
        let sCubed = s_ * s_ * s_

        return (
            4.0767416621 * lCubed - 3.3077115913 * mCubed + 0.2309699292 * sCubed,
            -1.2684380046 * lCubed + 2.6097574011 * mCubed - 0.3413193965 * sCubed,
            -0.0041960863 * lCubed - 0.7034186147 * mCubed + 1.707614701 * sCubed
        )
    }

    static func oklchToRgb(_ oklch: Oklch) -> Rgb {
        let (red, green, blue) = linearChannels(oklch)
        return Rgb(red: linearToSrgb(red), green: linearToSrgb(green), blue: linearToSrgb(blue))
    }

    static func isInGamut(_ oklch: Oklch) -> Bool {
        let (red, green, blue) = linearChannels(oklch)
        return [red, green, blue].allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 }
    }

    static func clampToGamut(_ oklch: Oklch) -> Oklch {
        if isInGamut(oklch) { return oklch }
        var low = 0.0
        var high = oklch.chroma
        for _ in 0..<24 {
            let middle = (low + high) / 2
            var probe = oklch
            probe.chroma = middle
            if isInGamut(probe) { low = middle } else { high = middle }
        }
        var result = oklch
        result.chroma = low
        return result
    }

    static func hexToOklch(_ input: String) -> Oklch? {
        guard let rgb = parseHex(input) else { return nil }
        func linear(_ value: Int) -> Double {
            let channel = Double(value) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let red = linear(rgb.red)
        let green = linear(rgb.green)
        let blue = linear(rgb.blue)

        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)

        let labA = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
        let labB = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s

        return Oklch(
            lightness: 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
            chroma: hypot(labA, labB),
            hue: ((atan2(labB, labA) * 180) / Double.pi + 360).truncatingRemainder(dividingBy: 360)
        )
    }

    /// `searchLightnessForContrast` with a single floor.
    static func searchLightness(_ color: Oklch, against: Rgb, floor: Double, bound: Double) -> Oklch {
        func candidate(_ lightness: Double) -> Oklch {
            var probe = color
            probe.lightness = max(0, min(1, lightness))
            let fitted = clampToGamut(probe)
            return Oklch(
                lightness: round(fitted.lightness, 4),
                chroma: (fitted.chroma * 10000).rounded(.down) / 10000,
                hue: round(fitted.hue, 2)
            )
        }
        func share(_ oklch: Oklch) -> Double {
            contrast(oklchToRgb(oklch), against) / floor
        }

        let start = candidate(color.lightness)
        if share(start) >= 1 { return start }

        let steps = 100
        var failing = color.lightness
        var best = start
        var bestShare = share(start)
        for step in 1...steps {
            let lightness = color.lightness + ((bound - color.lightness) * Double(step)) / Double(steps)
            let current = share(candidate(lightness))
            if current >= 1 {
                var passing = lightness
                for _ in 0..<20 {
                    let middle = (failing + passing) / 2
                    if share(candidate(middle)) >= 1 { passing = middle } else { failing = middle }
                }
                return candidate(passing)
            }
            if current > bestShare {
                best = candidate(lightness)
                bestShare = current
            }
            failing = lightness
        }
        return best
    }

    private static func linearToSrgb(_ value: Double) -> Int {
        let clamped = max(0, min(1, value))
        let encoded = clamped <= 0.0031308
            ? 12.92 * clamped
            : 1.055 * pow(clamped, 1 / 2.4) - 0.055
        return Int(jsRound(encoded * 255))
    }
}
