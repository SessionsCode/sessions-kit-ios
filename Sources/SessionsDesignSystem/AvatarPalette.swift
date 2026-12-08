import SwiftUI

/// The colour a person with no photo, or a team that picked no colour, is
/// drawn in: the web `Avatar`'s `avatarColors`, so a face reads the same on
/// every client. The seed picks one of sixteen small offsets around the
/// theme's accent in OKLCH; the backdrop's lightness then sits in a band that
/// keeps the initials above WCAG AA — a deep tone of the accent under white
/// initials, or, for an accent lighter than 0.72, a light tone under black.
/// Android's `AvatarPalette` is the same rule.
public enum AvatarPalette {
    /// The web's `AVATAR_PALETTE`, in its order.
    static let palette: [(dHue: Double, dL: Double, dC: Double)] = [
        (0, 0, 0), (15, 0.08, -0.03), (-10, -0.06, 0.02), (22, 0.04, -0.01),
        (-20, 0.12, -0.04), (8, -0.1, 0.03), (-22, 0, 0.01), (20, 0.06, -0.02),
        (-5, 0.1, -0.03), (12, -0.08, 0.02), (-18, 0.04, -0.01), (5, 0.14, -0.05),
        (-12, -0.04, 0), (18, -0.02, 0.01), (2, 0.06, -0.04), (-15, 0.08, -0.02),
    ]

    // The web's `AVATAR_BANDS`.
    static let lightThreshold = 0.72
    static let lightCenterMin = 0.8
    static let darkCenterMin = 0.32
    static let darkCenterMax = 0.44
    static let lightnessMin = 0.25
    static let lightnessMax = 0.97
    static let chromaMax = 0.18

    /// The web stylesheet's unthemed accent, `#6366f1`.
    static let defaultAccentHex = "#6366f1"

    /// The web's `hashCode`: Java-style over UTF-16 units, 32-bit wrapping,
    /// then its absolute value, modulo the palette.
    public static func slot(for seed: String) -> Int {
        var hash: Int32 = 0
        for unit in seed.utf16 { hash = hash &* 31 &+ Int32(unit) }
        return Int(Int64(hash).magnitude % UInt64(palette.count))
    }

    /// The backdrop and initials colour for `seed` around `accent`, as OKLCH —
    /// the web's `avatarColors`, number for number.
    static func colors(seed: String, accent: MonogramColor.Oklch) -> (fill: MonogramColor.Oklch, light: Bool) {
        let slot = palette[slot(for: seed)]
        let light = accent.lightness > lightThreshold
        let center = light
            ? max(accent.lightness, lightCenterMin)
            : min(max(accent.lightness, darkCenterMin), darkCenterMax)
        let fill = MonogramColor.Oklch(
            lightness: min(lightnessMax, max(lightnessMin, center + slot.dL * 0.5)),
            chroma: min(chromaMax, max(0, accent.chroma + slot.dC)),
            hue: ((accent.hue + slot.dHue).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        )
        return (fill, light)
    }

    /// The backdrop and its initials for `seed` against a brand's accent hex
    /// (the web's unthemed `#6366f1` without one).
    public static func colors(seed: String, accentHex: String?) -> (fill: Color, ink: Color) {
        let accent = accentHex.flatMap(MonogramColor.hexToOklch)
            ?? MonogramColor.hexToOklch(defaultAccentHex)!
        let (fill, light) = colors(seed: seed, accent: accent)
        let rgb = MonogramColor.oklchToRgb(fill)
        return (
            Color(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255),
            light ? Color(white: 0) : Color(white: 1)
        )
    }
}
