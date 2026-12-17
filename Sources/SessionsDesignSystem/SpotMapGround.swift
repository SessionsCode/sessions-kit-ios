import SwiftUI

/// The ground every spot map sits on, in three layers: the surface under it,
/// 4% of the surface's text, then 5% of the accent; and a hairline round it of
/// the text mixed 40% toward the accent, at 10%. So a small map reads as the
/// room the buyer picked from, in the brand's colours, not a grey copy of it.
///
/// The same numbers as the web's `.Hero[data-background='map']` and the
/// picker's `.Viewport`, and Android's `SpotMapGround`. The layers are
/// see-through, as the web's are, so the ground takes whatever surface it sits
/// on and a dark brand's map stays dark.
public enum SpotMapGround {
    /// How much of the surface's text the ground carries.
    public static let textOpacity = 0.04
    /// How much of the accent lies over that.
    public static let accentOpacity = 0.05
    /// How far the hairline's text leans toward the accent.
    public static let hairlineAccent = 0.4
    /// How strong the hairline is drawn.
    public static let hairlineOpacity = 0.1

    /// The hairline round a framed map.
    public static func hairline(_ brand: BrandTheme) -> Color {
        brand.surfacePrimaryText.mix(with: brand.accentColor, by: hairlineAccent).opacity(hairlineOpacity)
    }
}

public extension Shape {
    /// This shape filled with the spot map's ground (``SpotMapGround``).
    func spotMapGround(_ brand: BrandTheme) -> some View {
        ZStack {
            fill(brand.surfacePrimaryText.opacity(SpotMapGround.textOpacity))
            fill(brand.accentColor.opacity(SpotMapGround.accentOpacity))
        }
    }
}

public extension View {
    /// The spot map's ground (``SpotMapGround``) behind this view, edge to
    /// edge: a band with no corners of its own.
    func spotMapGroundBand(_ brand: BrandTheme) -> some View {
        background(Rectangle().spotMapGround(brand))
    }
}
