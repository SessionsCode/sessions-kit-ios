import SwiftUI
import SessionsDesignSystem

/// A challenge's own colours, as the web derives them: the accent the board's highlight and the join panel wear, the
/// finished material (the pinned card, medal and celebration), the leader's
/// rank-1 fill, and the winner's material. Every colour is authored as an
/// `oklch(L C H)` string (or hex), converted to sRGB here.
struct ChallengeAppearance: Sendable, Hashable {
    /// A filled surface and the ink that reads on it.
    struct Material: Sendable, Hashable {
        let base: Color
        let secondary: Color
        let on: Color
    }

    /// The challenge's accent, or nil to wear the business's brand accent.
    let accent: Color?
    /// The far stop of its gradient band; nil keeps it single-toned.
    let secondary: Color?
    /// The finished state — authored, else the accent accentuated, else gold.
    let finished: Material
    /// The current leader's rank-1 fill, when one is authored.
    let leader: Material?
    /// A first-place finish — winner, else leader, else finished colours.
    let winner: Material

    /// The web's default achievement gold (`--achievement-gold`), for a
    /// challenge with no colours of its own.
    static let gold = Material(
        base: Color(red: 0xd9 / 255, green: 0xa5 / 255, blue: 0x21 / 255),
        secondary: Color(red: 0xa3 / 255, green: 0x78 / 255, blue: 0x1a / 255),
        on: Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255)
    )

    init(
        accentColor: String?,
        secondaryColor: String?,
        completedColors: ChallengeColorPairData?,
        leaderColors: ChallengeColorPairData?,
        winnerColors: ChallengeColorPairData?
    ) {
        let accent = accentColor.flatMap(OKLCH.parse)
        let secondary = secondaryColor.flatMap(OKLCH.parse)
        self.accent = accent?.color
        self.secondary = secondary?.color

        let finished: Material
        if let authored = Self.material(completedColors) {
            finished = authored
        } else if let accent {
            let base = accent.accentuated
            let far = secondary?.accentuated ?? base
            finished = Material(base: base.color, secondary: far.color, on: OKLCH.on(base, far))
        } else {
            finished = Self.gold
        }
        self.finished = finished
        let leader = Self.material(leaderColors)
        self.leader = leader
        self.winner = Self.material(winnerColors) ?? leader ?? finished
    }

    /// The finish this viewer earned: first place's material for a win.
    func finish(won: Bool) -> Material { won ? winner : finished }

    private static func material(_ pair: ChallengeColorPairData?) -> Material? {
        guard let pair, let base = OKLCH.parse(pair.accentColor) else { return nil }
        let far = pair.secondaryColor.flatMap(OKLCH.parse) ?? base
        return Material(base: base.color, secondary: far.color, on: OKLCH.on(base, far))
    }
}

extension ChallengeAppearance {
    init(_ challenge: ChallengeDetailQuery.Data.Challenge) {
        self.init(
            accentColor: challenge.accentColor,
            secondaryColor: challenge.secondaryColor,
            completedColors: challenge.completedColors,
            leaderColors: challenge.leaderColors,
            winnerColors: challenge.winnerColors
        )
    }

    init(_ challenge: ChallengeViewerRegistrationData.Challenge) {
        self.init(
            accentColor: challenge.accentColor,
            secondaryColor: challenge.secondaryColor,
            completedColors: challenge.completedColors,
            leaderColors: challenge.leaderColors,
            winnerColors: challenge.winnerColors
        )
    }
}

/// An OKLCH colour, converted to sRGB the way the web's colour maths does.
struct OKLCH: Sendable, Hashable {
    let lightness: Double
    let chroma: Double
    let hue: Double

    /// `oklch(L C H)` or `#rrggbb`.
    static func parse(_ input: String) -> OKLCH? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("oklch(") && trimmed.hasSuffix(")") {
            let inner = trimmed.dropFirst(6).dropLast()
            let parts = inner.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
            guard parts.count == 3 else { return nil }
            return OKLCH(lightness: parts[0], chroma: parts[1], hue: parts[2])
        }
        guard let rgb = RGB(hex: trimmed) else { return nil }
        return rgb.oklch
    }

    var rgb: RGB {
        let radians = hue * .pi / 180
        let a = chroma * cos(radians)
        let b = chroma * sin(radians)
        let l_ = lightness + 0.3963377774 * a + 0.2158037573 * b
        let m_ = lightness - 0.1055613458 * a - 0.0638541728 * b
        let s_ = lightness - 0.0894841775 * a - 1.291485548 * b
        let l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_
        return RGB(
            red: RGB.encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: RGB.encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: RGB.encode(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s)
        )
    }

    var color: Color { rgb.color }

    /// `accentuateChallengeColor`: halfway to a bright lightness, a touch more
    /// chroma — the default finished material for a challenge with an accent.
    var accentuated: OKLCH {
        OKLCH(
            lightness: lightness + (0.75 - lightness) / 2,
            chroma: min(chroma * 1.25, 0.37),
            hue: hue
        )
    }

    /// Dark ink on a light material, white on a dark one — whichever reads
    /// better across both stops.
    static func on(_ base: OKLCH, _ far: OKLCH) -> Color {
        let luminance = min(base.rgb.luminance, far.rgb.luminance)
        let dark = RGB(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255)
        let contrastWithWhite = 1.05 / (luminance + 0.05)
        let contrastWithDark = (luminance + 0.05) / (dark.luminance + 0.05)
        return contrastWithDark >= contrastWithWhite ? dark.color : .white
    }
}

/// Gamma-encoded sRGB, each channel 0…1.
struct RGB: Sendable, Hashable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return nil }
        red = Double((value >> 16) & 0xff) / 255
        green = Double((value >> 8) & 0xff) / 255
        blue = Double(value & 0xff) / 255
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    static func encode(_ linear: Double) -> Double {
        let clamped = min(max(linear, 0), 1)
        return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055
    }

    private static func decode(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    var luminance: Double {
        0.2126 * Self.decode(red) + 0.7152 * Self.decode(green) + 0.0722 * Self.decode(blue)
    }

    var oklch: OKLCH {
        let r = Self.decode(red), g = Self.decode(green), b = Self.decode(blue)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        var hue = atan2(bb, a) * 180 / .pi
        if hue < 0 { hue += 360 }
        return OKLCH(lightness: lightness, chroma: (a * a + bb * bb).squareRoot(), hue: hue)
    }
}
