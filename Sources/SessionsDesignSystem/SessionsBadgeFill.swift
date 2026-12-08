import Foundation

/// The colours of the small Sessions badge on a business's sign-in sheet — the
/// S on the corner of the business's mark. A port of the web's
/// `sessionsBadgeFill`, on the same colour
/// math as ``BrandMonogram``, so every client paints the same badge for the
/// same brand.
///
/// The badge takes the brand gradient, else the accent, with a white or
/// near-black S — but only when every point of that fill clears
/// ``contrastFloor`` against the sheet's surface (the brand's primary surface
/// background) and the S clears it on every point of the fill. Stops are never
/// walked in lightness: a recoloured brand colour isn't the brand. When
/// neither passes, `init` fails and the caller keeps the default badge (the
/// surface's ink, with the S knocked out in the surface).
public struct SessionsBadgeFill: Sendable, Hashable {
    public enum Source: String, Sendable, Hashable {
        case gradient
        case accent
    }

    /// Which brand colour painted the badge.
    public let source: Source
    /// Paint-order stops. One stop is a solid fill.
    public let stops: [BrandMonogram.Stop]
    /// CSS `linear-gradient` angle in degrees (0 = up, clockwise).
    public let angle: Double
    /// The S, `#rrggbb`.
    public let ink: String

    /// WCAG 1.4.11's floor for graphical objects: the badge is a mark, not text.
    public static let contrastFloor = 3.0

    /// The themed badge, or `nil` to keep the default one.
    public init?(
        surfaceHex: String?,
        gradientFromHex: String?,
        gradientToHex: String? = nil,
        balance: Double? = nil,
        angle: Double? = nil,
        accentHex: String? = nil
    ) {
        guard let surface = surfaceHex.flatMap(MonogramColor.parseHex) else { return nil }
        var candidates: [(Source, String, String?)] = []
        if let from = gradientFromHex, !from.isEmpty { candidates.append((.gradient, from, gradientToHex)) }
        if let accent = accentHex, !accent.isEmpty { candidates.append((.accent, accent, nil)) }

        for (source, from, to) in candidates {
            guard let fromRgb = MonogramColor.parseHex(from) else { continue }
            let toRgb = to.flatMap(MonogramColor.parseHex)
            let stops = toRgb.map { [fromRgb, MonogramColor.mix(fromRgb, $0, 0.5), $0] } ?? [fromRgb]
            let resolvedBalance = Self.clamp(source == .gradient ? balance ?? 50 : 50, 0, 100)
            let resolvedAngle = Self.clamp(source == .gradient ? angle ?? 135 : 135, 0, 360)
            let offsets: [Double] = toRgb == nil ? [0] : [0, resolvedBalance / 100, 1]

            guard BrandMonogram.worstContrast(stops, surface) >= Self.contrastFloor else { continue }
            let lightWorst = BrandMonogram.worstContrast(stops, MonogramColor.parseHex(BrandMonogram.inkLight)!)
            let darkWorst = BrandMonogram.worstContrast(stops, MonogramColor.parseHex(BrandMonogram.inkDark)!)
            guard max(lightWorst, darkWorst) >= Self.contrastFloor else { continue }

            self.source = source
            self.stops = zip(stops, offsets).map { BrandMonogram.Stop(hex: MonogramColor.hex($0), offset: $1) }
            self.angle = resolvedAngle
            self.ink = lightWorst >= darkWorst ? BrandMonogram.inkLight : BrandMonogram.inkDark
            return
        }
        return nil
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        max(lower, min(upper, value))
    }
}

public extension BrandTheme {
    /// The themed Sessions badge for this brand's sign-in sheet, or `nil` to
    /// keep the default (see ``SessionsBadgeFill``).
    var sessionsBadge: SessionsBadgeFill? {
        SessionsBadgeFill(
            surfaceHex: surfacePrimaryBackgroundHex,
            gradientFromHex: brandGradientFromHex,
            gradientToHex: brandGradientToHex,
            balance: brandGradientBalance,
            angle: brandGradientAngle,
            accentHex: accentHex
        )
    }
}
