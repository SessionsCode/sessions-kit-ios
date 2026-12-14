import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Decoded form of the v2 brand theme exposed by `BusinessBrand.theming`
/// / `OrganizationBrand.theming`. Each `BrandThemeToken` is a CSS-style
/// `--sessions-*` custom property with a hex (for colors) or
/// pre-formatted string value — the server-side expander resolves OKLCH
/// to hex on the way out, so Swift consumers can hand the value straight
/// to `Color(hex:)` without any color math.
///
/// Use `BrandTheme.init(colorScheme:tokens:)` to wrap a query result, then
/// read named values through the typed accessors (`brand.accentColor`,
/// `brand.surfacePrimaryBackground`, `brand.radii.card`) or fall back to
/// `brand.value(_:)` for tokens the wrapper doesn't expose directly.
public struct BrandTheme: Sendable, Hashable {
    public enum ColorScheme: String, Codable, Sendable, Hashable {
        case light
        case dark
    }

    /// A single `{name, value}` pair from the GraphQL `theming` array.
    /// Conforms to `Decodable` so query response structs can use it
    /// directly, and `Encodable` so a brand can be kept on disk
    /// (``BusinessIdentity``).
    public struct Token: Codable, Sendable, Hashable {
        public let name: String
        public let value: String

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }

    public let colorScheme: ColorScheme
    /// The brand's corner radii, resolved once from its radius tokens. See
    /// ``BrandRadii``; `.neutral` resolves to ``BrandRadii/standard``.
    public let radii: BrandRadii
    private let tokens: [String: String]

    /// The tokens the theme was made from, in name order: what a brand
    /// keeps on disk to be made again (``BusinessIdentity``).
    public var tokenList: [Token] {
        tokens.map { Token(name: $0.key, value: $0.value) }.sorted { $0.name < $1.name }
    }

    public init(colorScheme: ColorScheme, tokens: [Token]) {
        self.colorScheme = colorScheme
        var map: [String: String] = [:]
        map.reserveCapacity(tokens.count)
        for token in tokens {
            map[token.name] = token.value
        }
        self.tokens = map
        self.radii = BrandRadii(tokens: map)
    }

    /// The fallback theme used before a business's brand has loaded (and as
    /// the environment default). Resolves entirely to adaptive system colors.
    public static let neutral = BrandTheme(colorScheme: .light, tokens: [])

    /// Bridges the brand's declared scheme to SwiftUI so a dark-brand
    /// business renders its surfaces against a dark chrome.
    public var preferredColorScheme: SwiftUI.ColorScheme {
        switch colorScheme {
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Returns the raw token value (typically a hex color, but may be a
    /// length, font family, etc. depending on the token), or `nil` when
    /// the server didn't emit this name.
    public func value(_ name: String) -> String? {
        tokens[name]
    }

    // MARK: - Named colors
    //
    // Hex strings as emitted by `serializeSessionsCssVariables`. The
    // matching `*Color` accessor parses each to a SwiftUI `Color`; on a
    // parse failure (shouldn't happen — values come from the server) it
    // falls back to `Color.accentColor` for action colors and
    // `Color.clear` for surfaces, keeping render code total.

    public var surfacePrimaryBackgroundHex: String? {
        value("--sessions-color-surface-primary-background")
    }
    public var surfacePrimaryTextHex: String? {
        value("--sessions-color-surface-primary-text")
    }
    public var surfacePrimaryTextSubduedHex: String? {
        value("--sessions-color-surface-primary-text-subdued")
    }
    public var surfacePrimaryBorderHex: String? {
        value("--sessions-color-surface-primary-border")
    }
    public var surfaceSecondaryBackgroundHex: String? {
        value("--sessions-color-surface-secondary-background")
    }
    public var surfaceTertiaryBackgroundHex: String? {
        value("--sessions-color-surface-tertiary-background")
    }
    public var accentHex: String? { value("--sessions-color-accent") }
    public var accentOnHex: String? { value("--sessions-color-accent-on") }
    public var accentTextHex: String? { value("--sessions-color-accent-text") }
    public var criticalHex: String? { value("--sessions-color-critical") }
    public var positiveHex: String? { value("--sessions-color-positive") }
    public var brandGradientFromHex: String? {
        value("--sessions-brand-gradient-from")
    }
    public var brandGradientToHex: String? {
        value("--sessions-brand-gradient-to")
    }
    /// The gradient's midpoint position, 0–100, from the
    /// `--sessions-brand-gradient-balance` token (`"35%"`).
    public var brandGradientBalance: Double? {
        Self.leadingNumber(value("--sessions-brand-gradient-balance"))
    }
    /// The gradient's CSS angle in degrees, from the
    /// `--sessions-brand-gradient-angle` token (`"160deg"`).
    public var brandGradientAngle: Double? {
        Self.leadingNumber(value("--sessions-brand-gradient-angle"))
    }

    /// The default-mark fill for a business with no icon — the brand
    /// gradient with ink that clears 4.5:1 across all of it. `nil` when the
    /// theme has no gradient (a neutral theme), so callers keep their tint.
    public var monogram: BrandMonogram? {
        guard let from = brandGradientFromHex else { return nil }
        return BrandMonogram(
            fromHex: from,
            toHex: brandGradientToHex,
            balance: brandGradientBalance,
            angle: brandGradientAngle
        )
    }

    /// JavaScript `parseFloat`: the number a token value starts with,
    /// ignoring a trailing unit.
    static func leadingNumber(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let prefix = trimmed.prefix { $0.isNumber || $0 == "." || $0 == "-" || $0 == "+" }
        return Double(prefix)
    }

    public var surfacePrimaryBackground: Color {
        Color(hex: surfacePrimaryBackgroundHex) ?? .sessionsBackground
    }
    public var surfacePrimaryText: Color {
        Color(hex: surfacePrimaryTextHex) ?? .primary
    }
    public var surfacePrimaryTextSubdued: Color {
        Color(hex: surfacePrimaryTextSubduedHex) ?? .sessionsSubduedText
    }
    public var surfacePrimaryBorder: Color {
        Color(hex: surfacePrimaryBorderHex) ?? .sessionsSeparator
    }
    public var surfaceSecondaryBackground: Color {
        Color(hex: surfaceSecondaryBackgroundHex) ?? .sessionsSecondaryBackground
    }
    public var surfaceTertiaryBackground: Color {
        Color(hex: surfaceTertiaryBackgroundHex) ?? .sessionsTertiaryBackground
    }
    public var accentColor: Color {
        Color(hex: accentHex) ?? .accentColor
    }
    public var accentOnColor: Color {
        Color(hex: accentOnHex) ?? .white
    }
    /// The accent as ink on the page — labels, links and icons painted in
    /// the accent straight onto a surface. The brand derivation walks it to
    /// WCAG AA on the brand's surfaces (the web's `accent.text`), so a pale accent still reads; it is the
    /// accent itself wherever that already does. Fills keep `accentColor`.
    public var accentTextColor: Color {
        Color(hex: accentTextHex) ?? accentColor
    }
    public var criticalColor: Color {
        Color(hex: criticalHex) ?? .sessionsCriticalText
    }
    public var positiveColor: Color {
        Color(hex: positiveHex) ?? .sessionsPositiveText
    }

    // MARK: - Typography

    /// CSS font-family string from the brand theme. Pass the first
    /// parsed family to SwiftUI via `Font.custom(_:size:)`; falls back
    /// to the system font when unset.
    public var typographyFamily: String? {
        value("--sessions-typography-family")
    }
    public var typographyHeadingFamily: String? {
        value("--sessions-typography-heading-family") ?? typographyFamily
    }

    /// Resolves a brand body font at the given size, falling back to the
    /// system font when the business hasn't published a custom family.
    public func bodyFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Self.font(stack: typographyFamily, size: size, weight: weight)
    }

    /// Resolves a brand heading font at the given size, falling back to the
    /// system font when unset.
    public func headingFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        Self.font(stack: typographyHeadingFamily, size: size, weight: weight)
    }

    /// The brand's heading font, condensed the way the web's
    /// `font-stretch: 75%` is: a loaded webfont with a `wdth` axis is set on
    /// it, one without keeps its own width (as a browser draws it), and the
    /// system fallback takes its condensed width. Use this, never
    /// `.fontWidth(.condensed)` on ``headingFont(size:weight:)``, which
    /// drops a loaded webfont for the regular system font.
    public func condensedHeadingFont(size: CGFloat, weight: Font.Weight) -> Font {
        Self.font(stack: typographyHeadingFamily, size: size, weight: weight, width: 75)
    }

    /// The first family of `stack` this device can draw: a brand webfont
    /// loaded by ``BrandFonts`` (set at the exact weight, on a variable
    /// face's axis), else an installed family, else the system font.
    private static func font(stack: String?, size: CGFloat, weight: Font.Weight, width: Double? = nil) -> Font {
        // Read so the text redraws in the brand's webfont once it arrives
        // (a page drawn before it loaded otherwise keeps the fallback).
        _ = BrandFontGeneration.shared.value
        let condensed = width.map { $0 < 100 } ?? false
        guard let family = firstFamily(stack) else {
            return condensed ? .system(size: size, weight: weight).width(.condensed) : .system(size: size, weight: weight)
        }
        if let loaded = BrandFonts.shared.font(family: family, size: size, weight: weight, width: width) {
            return loaded
        }
        return .custom(family, size: size).weight(weight)
    }

    /// CSS font-family stacks are comma separated; SwiftUI's `Font.custom`
    /// takes a single PostScript/family name. Walk the stack to the first
    /// family this device can draw: a generic (`system-ui`, `sans-serif`, …)
    /// means the system font, and so does a family that isn't installed —
    /// `Font.custom` with a missing name falls back to the system font but
    /// drops the weight, so the default `system-ui` stack drew bold headings
    /// regular.
    private static func firstFamily(_ stack: String?) -> String? {
        guard let stack else { return nil }
        for entry in stack.split(separator: ",") {
            let family = entry.trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
            if family.isEmpty { continue }
            if genericFamilies.contains(family.lowercased()) { return nil }
            if BrandFonts.shared.hasFamily(family) { return family }
            #if canImport(UIKit)
            if UIFont.familyNames.contains(family) || UIFont(name: family, size: 12) != nil {
                return family
            }
            #else
            return family
            #endif
        }
        return nil
    }

    private static let genericFamilies: Set<String> = [
        "system-ui", "-apple-system", "blinkmacsystemfont", "ui-sans-serif",
        "ui-serif", "ui-monospace", "ui-rounded", "sans-serif", "serif",
        "monospace", "cursive", "fantasy",
    ]
}

// MARK: - SwiftUI environment

extension BrandTheme {
    /// This theme with some tokens replaced, keeping its scheme and the rest.
    public func overriding(_ overrides: [String: String]) -> BrandTheme {
        let merged = tokens.merging(overrides) { _, new in new }
        return BrandTheme(colorScheme: colorScheme, tokens: merged.map { Token(name: $0.key, value: $0.value) })
    }
}

private struct BrandThemeKey: EnvironmentKey {
    static let defaultValue = BrandTheme.neutral
}

public extension EnvironmentValues {
    /// The active per-business brand theme. Defaults to `.neutral` so views
    /// render with adaptive system colors until a business loads.
    var brandTheme: BrandTheme {
        get { self[BrandThemeKey.self] }
        set { self[BrandThemeKey.self] = newValue }
    }
}

public extension View {
    /// Injects `theme` into the environment and applies the brand's preferred
    /// color scheme so child surfaces read brand colors without prop-drilling.
    /// It also starts loading the brand's webfonts, for its headings.
    func brandTheme(_ theme: BrandTheme) -> some View {
        environment(\.brandTheme, theme)
            .environment(\.colorScheme, theme.preferredColorScheme)
            .loadsBrandFonts(theme)
    }
}

public extension Color {
    /// Parses a `#RRGGBB` (with or without leading `#`) hex string into a
    /// SwiftUI `Color`. Returns `nil` for nil input, non-6-digit strings,
    /// or anything that isn't a valid hex integer.
    init?(hex: String?) {
        guard let hex else { return nil }
        let cleaned = hex
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else {
            return nil
        }
        let red = Double((value >> 16) & 0xff) / 255
        let green = Double((value >> 8) & 0xff) / 255
        let blue = Double(value & 0xff) / 255
        self.init(red: red, green: green, blue: blue)
    }
}
