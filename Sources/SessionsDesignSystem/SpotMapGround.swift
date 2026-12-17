import SwiftUI

/// The ground every spot map sits on, in three layers: the surface under it,
/// a share of the surface's text, then a share of the accent; and a hairline
/// round it. So a small map reads as the room the buyer picked from, in the
/// brand's colours, not a grey copy of it.
///
/// Per scheme. On a light surface, a whisper of the text and the accent:
/// paper, barely tinted, so the seats carry the colour. On a dark one, the
/// surface lifted by more of the text, so the map reads as a panel of its own
/// rather than a hole in the card, and only a trace of the accent, which on
/// near-black turns every grey a muddy brown; its hairline is the text alone.
///
/// The same numbers as the web's `.Hero[data-background='map']` and the
/// picker's `.Viewport`, Android's `SpotMapGround` and the booking email's
/// picture (`mapBackground`). The layers are see-through, as the web's are,
/// so the ground takes whatever surface it sits on and a dark brand's map
/// stays dark. The scheme is the environment's, so a neutral brand follows
/// the system into dark mode.
public enum SpotMapGround {
    /// The shares one scheme mixes.
    public struct Wash: Sendable, Equatable {
        /// How much of the surface's text the ground carries.
        public let text: Double
        /// How much of the accent lies over that.
        public let accent: Double
        /// How far the hairline's text leans toward the accent.
        public let hairlineAccent: Double
    }

    public static let light = Wash(text: 0.03, accent: 0.04, hairlineAccent: 0.4)
    public static let dark = Wash(text: 0.07, accent: 0.025, hairlineAccent: 0)
    /// How strong the hairline is drawn, in either scheme.
    public static let hairlineOpacity = 0.1

    public static func wash(_ scheme: ColorScheme) -> Wash {
        scheme == .dark ? dark : light
    }

    /// The hairline round a framed map, in the scheme it is drawn in.
    public static func hairline(_ brand: BrandTheme) -> SpotMapGroundStyle {
        SpotMapGroundStyle(brand: brand, layer: .hairline)
    }
}

/// One of the ground's colours, resolved against the scheme it is drawn in.
public struct SpotMapGroundStyle: ShapeStyle {
    public enum Layer: Sendable { case text, accent, hairline }

    let brand: BrandTheme
    let layer: Layer

    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let wash = SpotMapGround.wash(environment.colorScheme)
        let color: Color
        switch layer {
        case .text:
            color = brand.surfacePrimaryText.opacity(wash.text)
        case .accent:
            color = brand.accentColor.opacity(wash.accent)
        case .hairline:
            color = brand.surfacePrimaryText
                .mix(with: brand.accentColor, by: wash.hairlineAccent)
                .opacity(SpotMapGround.hairlineOpacity)
        }
        return color.resolve(in: environment)
    }
}

public extension Shape {
    /// This shape filled with the spot map's ground (``SpotMapGround``).
    func spotMapGround(_ brand: BrandTheme) -> some View {
        ZStack {
            fill(SpotMapGroundStyle(brand: brand, layer: .text))
            fill(SpotMapGroundStyle(brand: brand, layer: .accent))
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
