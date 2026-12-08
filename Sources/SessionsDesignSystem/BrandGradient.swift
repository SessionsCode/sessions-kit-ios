import SwiftUI

/// A diagonal gradient built from the brand's `--sessions-brand-gradient-from`
/// / `-to` tokens, falling back to a tasteful accent wash when unset. Used
/// behind business hero headers and feature banners.
public struct BrandGradient: View {
    @Environment(\.brandTheme) private var brand

    public init() {}

    public var body: some View {
        LinearGradient(
            colors: colors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var colors: [Color] {
        let from = Color(hex: brand.brandGradientFromHex)
        let to = Color(hex: brand.brandGradientToHex)
        switch (from, to) {
        case let (from?, to?):
            return [from, to]
        case let (from?, nil):
            return [from, from.opacity(0.6)]
        default:
            return [brand.accentColor.opacity(0.85), brand.accentColor.opacity(0.45)]
        }
    }
}

public extension BrandMonogram {
    /// The fill as a SwiftUI gradient over a square, matching the web's CSS
    /// `linear-gradient(<angle>deg, …)` (``cssLinearGradient(stops:angle:)``).
    var linearGradient: LinearGradient {
        cssLinearGradient(stops: stops, angle: angle)
    }

    /// The initials colour.
    var inkColor: Color {
        Color(hex: ink) ?? .white
    }
}

public extension SessionsBadgeFill {
    /// The badge's disc, matching the web's CSS `background`.
    var linearGradient: LinearGradient {
        cssLinearGradient(stops: stops, angle: angle)
    }

    /// The S.
    var inkColor: Color {
        Color(hex: ink) ?? .white
    }
}

/// Monogram-style stops as a SwiftUI gradient over a square, matching CSS
/// `linear-gradient(<angle>deg, …)`: 0deg points up and angles turn
/// clockwise, with the gradient line long enough that the corners land
/// exactly on the first and last stop. One stop paints solid.
func cssLinearGradient(stops: [BrandMonogram.Stop], angle: Double) -> LinearGradient {
    let gradientStops = stops.map { Gradient.Stop(color: Color(hex: $0.hex) ?? .clear, location: $0.offset) }
    let radians = angle * .pi / 180
    let dx = sin(radians)
    let dy = -cos(radians)
    let half = (abs(dx) + abs(dy)) / 2
    return LinearGradient(
        stops: gradientStops.count == 1
            ? [gradientStops[0], Gradient.Stop(color: gradientStops[0].color, location: 1)]
            : gradientStops,
        startPoint: UnitPoint(x: 0.5 - dx * half, y: 0.5 - dy * half),
        endPoint: UnitPoint(x: 0.5 + dx * half, y: 0.5 + dy * half)
    )
}
