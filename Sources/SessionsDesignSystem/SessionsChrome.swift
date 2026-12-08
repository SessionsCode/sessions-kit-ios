import SwiftUI

/// Sessions' own chrome, for screens no business has branded: the neutral theme
/// with the admin's indigo accent (`#6366F1`, web's default
/// `--sessions-color-accent`), the same pair as `BusinessBrand` and
/// `BusinessBrandDark` in the Android Business app.
///
/// The `AccentColor` asset can only hold one colour per appearance, so it can't
/// serve both jobs: white labels need `#6366F1` under them (4.47:1, and 2.98:1
/// on dark's `#818CF8`), while ink needs `#4C47D1` on the light page and
/// `#818CF8` on a dark card (5.70:1, and 3.81:1 in `#6366F1`). So the asset holds
/// the ink, which is what `Color.accentColor` and system controls draw, and
/// these tokens give the design system's fills their colour.
///
/// No `.tint` here: a tint set on the window recolours every toolbar icon, which
/// the asset's global accent leaves neutral.
public extension BrandTheme {
    static let sessionsChrome = BrandTheme(colorScheme: .light, tokens: [
        Token(name: "--sessions-color-accent", value: "#6366F1"),
        // That indigo walked to WCAG AA on the light page, as web's
        // `--qui-color-accent-text`: `#6366F1` itself is 4.47:1 on white.
        Token(name: "--sessions-color-accent-text", value: "#4C47D1"),
        Token(name: "--sessions-brand-gradient-from", value: "#6366F1"),
        Token(name: "--sessions-brand-gradient-to", value: "#4C47D1"),
    ])

    static let sessionsChromeDark = BrandTheme(colorScheme: .dark, tokens: [
        Token(name: "--sessions-color-accent", value: "#6366F1"),
        Token(name: "--sessions-color-accent-text", value: "#818CF8"),
        Token(name: "--sessions-brand-gradient-from", value: "#6366F1"),
        // Ends darker than light's so the Today hero's white text holds.
        Token(name: "--sessions-brand-gradient-to", value: "#3F3AB8"),
    ])
}

public extension View {
    /// Puts this view in ``BrandTheme/sessionsChrome``, following the appearance
    /// the window is in. A business's pages inside it set their own brand.
    func sessionsChrome() -> some View {
        modifier(SessionsChromeModifier())
    }
}

private struct SessionsChromeModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let brand: BrandTheme = colorScheme == .dark ? .sessionsChromeDark : .sessionsChrome
        content.brandTheme(brand)
    }
}
