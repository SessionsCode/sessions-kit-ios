import SwiftUI
import SessionsDesignSystem
#if canImport(UIKit)
import UIKit
#endif

/// The colours a theme source resolves to in one appearance, before they
/// become brand tokens.
struct KitPalette: Hashable, Sendable {
    var scheme: BrandTheme.ColorScheme
    var accent: KitColor
    /// The page under the cards (`surface-secondary`).
    var page: KitColor
    /// Cards and rows (`surface-primary`).
    var surface: KitColor
    /// Wells inside a card (`surface-tertiary`).
    var tertiary: KitColor
    var text: KitColor
    var subduedText: KitColor
    var border: KitColor
}

/// A theme source resolved: the brand every Sessions screen reads, and the
/// system font design to draw its text in.
struct KitResolvedTheme: Hashable {
    var brand: BrandTheme
    var fontDesign: SwiftUI.Font.Design?
}

/// Turns ``SessionsTheme/app`` and ``SessionsTheme/custom(accent:background:surface:text:corners:font:)``
/// into the `--sessions-*` tokens `BrandTheme` reads — the same names
/// `BusinessBrand.theming` sends for ``SessionsTheme/business`` — so the
/// shared screens follow every source with no work of their own.
enum KitThemeResolver {
    /// The host app's look in `scheme`: its accent over the system grouped
    /// backgrounds and labels.
    static func appPalette(scheme: BrandTheme.ColorScheme, accent: KitColor) -> KitPalette {
        let system = SystemColors.resolve(scheme)
        let surfaces = [system.page, system.surface, system.tertiary]
        return KitPalette(
            scheme: scheme,
            accent: accent,
            page: system.page,
            surface: system.surface,
            tertiary: system.tertiary,
            text: system.text.readable(on: surfaces),
            // iOS's secondary label sits under 4.5:1 on white; Sessions'
            // subdued text never does, on any surface it sits on.
            subduedText: system.subduedText.readable(on: surfaces),
            border: system.border
        )
    }

    /// `custom`'s colours over the app palette: a background sets the
    /// scheme (a dark one is a dark theme), and what's left out is derived
    /// from what was given. Text and subdued text — the host's own text
    /// colour too — are walked until they read at 4.5:1 on every surface
    /// they sit on: the page, cards and wells.
    /// A custom theme's palette from its resolved colours: the scheme is the
    /// background's when there is one, else the system's.
    static func customPalette(
        systemScheme: BrandTheme.ColorScheme,
        accent: KitColor,
        background: KitColor?,
        surface: KitColor?,
        text: KitColor?
    ) -> KitPalette {
        let scheme: BrandTheme.ColorScheme = background.map { $0.isDark ? .dark : .light } ?? systemScheme
        return customPalette(
            app: appPalette(scheme: scheme, accent: accent),
            accent: accent,
            background: background,
            surface: surface,
            text: text
        )
    }

    /// A dark surface a step lighter, or — where white text wouldn't read
    /// on that — a step darker.
    private static func raised(_ background: KitColor, by amount: Double) -> KitColor {
        let lighter = background.mixed(with: .white, amount)
        return KitColor.white.contrast(with: lighter) >= 4.6 ? lighter : background.mixed(with: .black, amount)
    }

    static func customPalette(
        app: KitPalette,
        accent: KitColor,
        background: KitColor?,
        surface: KitColor?,
        text: KitColor?
    ) -> KitPalette {
        var palette = app
        palette.accent = accent
        if let background {
            palette.page = background
            palette.scheme = background.isDark ? .dark : .light
            // Cards a step off the page: lighter on a light page, raised on a
            // dark one — unless raising them would take a dark page near the
            // crossover past it, where white text stops reading: then a step
            // darker instead.
            palette.surface = surface ?? (background.isDark
                ? Self.raised(background, by: 0.08)
                : background.mixed(with: .white, 0.6))
            palette.tertiary = background.isDark ? Self.raised(background, by: 0.14) : background
        } else if let surface {
            palette.surface = surface
        }
        let surfaces = [palette.page, palette.surface, palette.tertiary]
        let ink = text ?? (palette.surface.isDark ? KitColor.white : KitColor(red: 0.07, green: 0.07, blue: 0.08))
        if text != nil || background != nil || surface != nil {
            palette.text = ink.readable(on: surfaces)
            palette.subduedText = ink.mixed(with: palette.surface, 0.38).readable(on: surfaces)
            palette.border = ink.mixed(with: palette.surface, 0.84)
        } else {
            palette.text = palette.text.readable(on: surfaces)
            palette.subduedText = palette.subduedText.readable(on: surfaces)
        }
        return palette
    }

    /// The brand tokens for `palette`, with the corner and font choices.
    static func tokens(
        _ palette: KitPalette,
        corners: SessionsTheme.Corners = .rounded,
        font: SessionsTheme.Font = .system
    ) -> [BrandTheme.Token] {
        let ink = palette.accent.ink
        // The gradient's far end steps away from the ink, so the ink only
        // gains contrast across it (`brandAccentThemingTokens` on the web).
        let gradientTo = palette.accent.mixed(with: ink == .white ? .black : .white, palette.scheme == .dark ? 0.16 : 0.12)
        let accentText = palette.accent.readable(on: [palette.surface, palette.page, palette.tertiary])
        var tokens: [BrandTheme.Token] = [
            .init(name: "--sessions-color-accent", value: palette.accent.hex),
            .init(name: "--sessions-color-accent-on", value: ink.hex),
            .init(name: "--sessions-color-accent-text", value: accentText.hex),
            .init(name: "--sessions-brand-gradient-from", value: palette.accent.hex),
            .init(name: "--sessions-brand-gradient-to", value: gradientTo.hex),
            .init(name: "--sessions-color-surface-primary-background", value: palette.surface.hex),
            .init(name: "--sessions-color-surface-primary-text", value: palette.text.hex),
            .init(name: "--sessions-color-surface-primary-text-subdued", value: palette.subduedText.hex),
            .init(name: "--sessions-color-surface-primary-border", value: palette.border.hex),
            .init(name: "--sessions-color-surface-secondary-background", value: palette.page.hex),
            .init(name: "--sessions-color-surface-tertiary-background", value: palette.tertiary.hex),
        ]
        tokens += cornerTokens(corners)
        if case .custom(let family) = font, !family.trimmingCharacters(in: .whitespaces).isEmpty {
            tokens.append(.init(name: "--sessions-typography-family", value: family))
            tokens.append(.init(name: "--sessions-typography-heading-family", value: family))
        }
        return tokens
    }

    static func brand(
        _ palette: KitPalette,
        corners: SessionsTheme.Corners = .rounded,
        font: SessionsTheme.Font = .system
    ) -> BrandTheme {
        BrandTheme(colorScheme: palette.scheme, tokens: tokens(palette, corners: corners, font: font))
    }

    /// The radius scale for a corner choice, in the web's px (which
    /// `BrandRadii` scales to native: the web's 12px base step is native's
    /// 14pt button).
    static func cornerTokens(_ corners: SessionsTheme.Corners) -> [BrandTheme.Token] {
        func px(_ value: CGFloat) -> String { "\(Int(value.rounded()))px" }
        switch corners {
        case .rounded:
            return []
        case .square:
            return ["xs", "sm", "base", "lg", "xl", "full"].map { .init(name: "--sessions-radius-\($0)", value: "0px") }
        case .pill:
            return [
                .init(name: "--sessions-button-border-radius", value: "9999px"),
                .init(name: "--sessions-field-border-radius", value: "9999px"),
                .init(name: "--sessions-radius-full", value: "9999px"),
            ]
        case .radius(let points):
            // Native's button is the base step: 14pt for the web's 12px.
            let base = max(0, points) * 12 / 14
            return [
                .init(name: "--sessions-radius-xs", value: px(base / 3)),
                .init(name: "--sessions-radius-sm", value: px(base * 2 / 3)),
                .init(name: "--sessions-radius-base", value: px(base)),
                .init(name: "--sessions-radius-lg", value: px(base * 4 / 3)),
                .init(name: "--sessions-radius-xl", value: px(base * 2)),
            ]
        }
    }

    /// The system font design a font choice draws in; nil keeps the
    /// environment's.
    static func fontDesign(_ font: SessionsTheme.Font) -> SwiftUI.Font.Design? {
        switch font {
        case .system: nil
        case .rounded: .rounded
        case .serif: .serif
        case .custom: nil
        }
    }

    /// The host app's accent: its `AccentColor` asset (both appearances),
    /// else its window's tint, else the system's. `Color.accentColor` can't
    /// be used here: resolved outside a view's environment it is always the
    /// system blue.
    @MainActor static var hostAccent: Color {
        #if canImport(UIKit)
        if let asset = UIColor(named: "AccentColor", in: .main, compatibleWith: nil) {
            return Color(uiColor: asset)
        }
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        return Color(uiColor: window?.tintColor ?? .tintColor)
        #else
        return .accentColor
        #endif
    }

    /// `color` as an opaque sRGB colour in `scheme`.
    static func resolve(_ color: Color, scheme: BrandTheme.ColorScheme) -> KitColor {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme == .dark ? .dark : .light
        let resolved = color.resolve(in: environment)
        let background = scheme == .dark ? KitColor.black : KitColor.white
        return KitColor(
            red: Double(resolved.red),
            green: Double(resolved.green),
            blue: Double(resolved.blue),
            alpha: Double(resolved.opacity),
            over: background
        )
    }
}

/// The system grouped backgrounds and labels in one appearance.
private struct SystemColors {
    var page: KitColor
    var surface: KitColor
    var tertiary: KitColor
    var text: KitColor
    var subduedText: KitColor
    var border: KitColor

    static func resolve(_ scheme: BrandTheme.ColorScheme) -> SystemColors {
        #if canImport(UIKit)
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        func color(_ ui: UIColor, over background: KitColor? = nil) -> KitColor {
            let resolved = ui.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return KitColor(red: r, green: g, blue: b, alpha: a, over: background ?? (scheme == .dark ? .black : .white))
        }
        let surface = color(.secondarySystemGroupedBackground)
        return SystemColors(
            page: color(.systemGroupedBackground),
            surface: surface,
            tertiary: color(.tertiarySystemGroupedBackground),
            text: color(.label, over: surface),
            subduedText: color(.secondaryLabel, over: surface),
            border: color(.separator, over: surface)
        )
        #else
        // macOS builds only for the tests: iOS's grouped colours, by value.
        switch scheme {
        case .light:
            let surface = KitColor.white
            return SystemColors(
                page: KitColor(red: 0.949, green: 0.949, blue: 0.969),
                surface: surface,
                tertiary: KitColor(red: 0.949, green: 0.949, blue: 0.969),
                text: .black,
                subduedText: KitColor(red: 0.235, green: 0.235, blue: 0.263, alpha: 0.6, over: surface),
                border: KitColor(red: 0.235, green: 0.235, blue: 0.263, alpha: 0.29, over: surface)
            )
        case .dark:
            let surface = KitColor(red: 0.110, green: 0.110, blue: 0.118)
            return SystemColors(
                page: .black,
                surface: surface,
                tertiary: KitColor(red: 0.173, green: 0.173, blue: 0.180),
                text: .white,
                subduedText: KitColor(red: 0.922, green: 0.922, blue: 0.961, alpha: 0.6, over: surface),
                border: KitColor(red: 0.329, green: 0.329, blue: 0.345, alpha: 0.6, over: surface)
            )
        }
        #endif
    }
}

extension SessionsTheme {
    /// This source resolved in `scheme`. `business` is the business's own
    /// brand once it has loaded; until then, Sessions' neutral theme in the
    /// system's appearance (as Android shows it).
    func resolved(scheme: BrandTheme.ColorScheme, appAccent: Color, business: BrandTheme?) -> KitResolvedTheme {
        let accent = KitThemeResolver.resolve(appAccent, scheme: scheme)
        let app = KitThemeResolver.appPalette(scheme: scheme, accent: accent)
        switch self {
        case .business:
            if let business { return KitResolvedTheme(brand: business, fontDesign: nil) }
            return KitResolvedTheme(brand: scheme == .dark ? .sessionsChromeDark : .sessionsChrome, fontDesign: nil)
        case .app:
            return KitResolvedTheme(brand: KitThemeResolver.brand(app), fontDesign: nil)
        case .custom(let accent, let background, let surface, let text, let corners, let font):
            // A background decides the scheme, so resolve the rest in it.
            let backgroundColor = background.map { KitThemeResolver.resolve($0, scheme: scheme) }
            let customScheme: BrandTheme.ColorScheme = backgroundColor.map { $0.isDark ? .dark : .light } ?? scheme
            let palette = KitThemeResolver.customPalette(
                systemScheme: scheme,
                accent: accent.kit(customScheme),
                background: background.map { $0.kit(customScheme) },
                surface: surface.map { $0.kit(customScheme) },
                text: text.map { $0.kit(customScheme) }
            )
            return KitResolvedTheme(
                brand: KitThemeResolver.brand(palette, corners: corners, font: font),
                fontDesign: KitThemeResolver.fontDesign(font)
            )
        }
    }
}

private extension Color {
    func kit(_ scheme: BrandTheme.ColorScheme) -> KitColor {
        KitThemeResolver.resolve(self, scheme: scheme)
    }
}
