import SwiftUI

/// The booked page's resource cards (what paid, where to check in, the
/// check-in code) share one quiet surface, so they read as one family under
/// the timeline's steps: a faint wash of the text colour, a hairline of it,
/// and the brand's card corner, capped so a brand with pill corners doesn't
/// turn a two-line card into a stadium. Ink tints rather than a surface
/// colour, so the card holds on any brand background, light or dark. The
/// web's `ResourceCard.module.css`, Android's `Modifier.resourceCard()`.
public enum SessionsResourceCard {
    /// Above and below a card's lines.
    public static let verticalPadding: CGFloat = 8
    /// Before a card's leading column.
    public static let leadingPadding: CGFloat = 12
    /// One line of a card: the height a line's leading mark centres on, and
    /// a one-line card's content (40 points with the padding).
    public static let lineHeight: CGFloat = 24
    /// The column a card's leading mark sits in (a card tile, a pin, a
    /// receipt mark).
    public static let leadingColumn: CGFloat = 32
    /// Between the lines of a card, so a split payment reads as one group.
    public static let lineSpacing: CGFloat = 4
    /// The wash's and the hairline's strength.
    public static let fillOpacity: Double = 0.05
    public static let strokeOpacity: Double = 0.1
    /// The corner's cap.
    public static let maxCornerRadius: CGFloat = 16

    /// The card corner for a brand.
    public static func cornerRadius(_ radii: BrandRadii) -> CGFloat {
        min(radii.card, maxCornerRadius)
    }
}

private struct SessionsResourceCardSurface: ViewModifier {
    @Environment(\.brandTheme) private var brand

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SessionsResourceCard.cornerRadius(brand.radii), style: .continuous)
        content
            .background(brand.surfacePrimaryText.opacity(SessionsResourceCard.fillOpacity))
            .clipShape(shape)
            .overlay(shape.strokeBorder(brand.surfacePrimaryText.opacity(SessionsResourceCard.strokeOpacity), lineWidth: 1))
            .contentShape(shape)
    }
}

public extension View {
    /// Draws this content on the booked page's resource-card surface
    /// (``SessionsResourceCard``).
    func sessionsResourceCard() -> some View {
        modifier(SessionsResourceCardSurface())
    }
}
