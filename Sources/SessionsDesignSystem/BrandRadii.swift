import SwiftUI

/// The corner radii a business's brand resolves to on native, read from the
/// `--sessions-radius-*` scale and the per-component
/// `--sessions-{button,card,sheet,field}-border-radius` tokens in
/// `BusinessBrand.theming`.
///
/// Native has always drawn slightly rounder corners than the web (cards at
/// 18 pt where the web uses 12 px), and those are the values people already
/// know the apps by. So each step keeps its native default and scales by how
/// far the brand has moved that step from the web default: a brand on the
/// default scale renders exactly as before, a brand that squares its corners
/// takes every step to zero, and a brand that doubles its scale doubles them.
///
/// Read it from the environment through `brand.radii` rather than holding on
/// to literals, so the whole app follows a brand switch:
///
/// ```swift
/// @Environment(\.brandTheme) private var brand
/// RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
/// ```
public struct BrandRadii: Sendable, Hashable {
    public var xs: CGFloat
    public var sm: CGFloat
    /// The base step — `--sessions-radius-base` on the web.
    public var md: CGFloat
    public var lg: CGFloat
    public var xl: CGFloat
    /// The brand's fully-round value. Shapes that should read as circles or
    /// pills use ``round`` instead, which also squares off with the brand.
    public var full: CGFloat

    /// `SessionsButtonStyle` and other filled actions.
    public var button: CGFloat
    /// `SessionsCard`, metric tiles, and every surface that reads as a card.
    public var card: CGFloat
    /// The top corners of sheets.
    public var sheet: CGFloat
    /// Grouped form fields (`SessionsFieldGroup`).
    public var field: CGFloat

    public init(
        xs: CGFloat,
        sm: CGFloat,
        md: CGFloat,
        lg: CGFloat,
        xl: CGFloat,
        full: CGFloat,
        button: CGFloat? = nil,
        card: CGFloat? = nil,
        sheet: CGFloat? = nil,
        field: CGFloat? = nil
    ) {
        self.xs = xs
        self.sm = sm
        self.md = md
        self.lg = lg
        self.xl = xl
        self.full = full
        self.button = button ?? md
        self.card = card ?? lg
        self.sheet = sheet ?? xl
        self.field = field ?? lg
    }

    /// Today's native values, used before a brand loads and for any token the
    /// server did not send.
    public static let standard = BrandRadii(xs: 6, sm: 10, md: 14, lg: 18, xl: 24, full: 999)

    /// The radius for shapes that are round by default — badges, pills, dots,
    /// circular avatars, the sheet grabber. Mirrors the web's
    /// `min(var(--qui-radius-full), calc(var(--qui-radius-base) * 8))`: on the
    /// default scale it is far past half the height of any control, so they stay
    /// fully round; a brand that squares its corners takes it to zero, so it is
    /// not left with stray circles in otherwise hard-cornered chrome.
    ///
    /// Use it with `RoundedRectangle(cornerRadius:style: .circular)`. SwiftUI
    /// clamps a radius to half the shorter side, so at full size that draws
    /// exactly what `Capsule()` / `Circle()` did.
    public var round: CGFloat { min(full, md * 8) }

    /// The same scale with every value capped at its default, for elements that
    /// sit inside another rounded surface — a thumbnail in a card, a score box
    /// in a row. Mirrors the web's `min(var(--sessions-radius-*, X), X)`: they
    /// follow a brand that squares its corners, but never out-round the
    /// container around them when a brand turns its corners up.
    public var nested: BrandRadii {
        let standard = Self.standard
        return BrandRadii(
            xs: min(xs, standard.xs),
            sm: min(sm, standard.sm),
            md: min(md, standard.md),
            lg: min(lg, standard.lg),
            xl: min(xl, standard.xl),
            full: min(full, standard.full),
            button: min(button, standard.button),
            card: min(card, standard.card),
            sheet: min(sheet, standard.sheet),
            field: min(field, standard.field)
        )
    }

    /// The corner for a system-presented sheet (`.presentationCornerRadius`),
    /// or `nil` while the brand leaves its sheet radius at the default. System
    /// sheets draw the platform's own corner, concentric with the device, and a
    /// brand that has not asked for anything else keeps it; one that squares or
    /// softens its sheets gets its own radius instead.
    public var systemSheet: CGFloat? {
        sheet == Self.standard.sheet ? nil : sheet
    }

    /// A shape at ``round`` — the brand-aware stand-in for `Capsule()` and
    /// `Circle()`.
    public var roundShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: round, style: .circular)
    }
}

extension BrandRadii {
    /// The web defaults each native step is measured against
    /// (the web's `DEFAULT_RADII`).
    private enum Web {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let base: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    /// Resolves the radii from a brand's theming tokens, keyed by token name.
    init(tokens: [String: String]) {
        let standard = Self.standard
        func step(_ name: String, native: CGFloat, web: CGFloat) -> CGFloat {
            guard let px = Self.pixels(tokens["--sessions-radius-\(name)"]) else { return native }
            return native * px / web
        }
        let xs = step("xs", native: standard.xs, web: Web.xs)
        let sm = step("sm", native: standard.sm, web: Web.sm)
        let md = step("base", native: standard.md, web: Web.base)
        let lg = step("lg", native: standard.lg, web: Web.lg)
        let xl = step("xl", native: standard.xl, web: Web.xl)
        let full = min(Self.pixels(tokens["--sessions-radius-full"]) ?? standard.full, standard.full)

        // A component token is a resolved length, not the step the brand picked,
        // so scale it the same way against the web value of the component's
        // default step. A component set to the brand's `full` step is round
        // outright rather than scaled past it.
        let fullPx = Self.pixels(tokens["--sessions-radius-full"])
        func component(_ name: String, native: CGFloat, web: CGFloat, fallback: CGFloat) -> CGFloat {
            guard let px = Self.pixels(tokens["--sessions-\(name)-border-radius"]) else { return fallback }
            if px > 0, px == fullPx { return full }
            return min(native * px / web, full)
        }

        self.init(
            xs: xs,
            sm: sm,
            md: md,
            lg: lg,
            xl: xl,
            full: full,
            button: component("button", native: standard.button, web: Web.base, fallback: md),
            card: component("card", native: standard.card, web: Web.base, fallback: lg),
            sheet: component("sheet", native: standard.sheet, web: Web.lg, fallback: xl),
            field: component("field", native: standard.field, web: Web.base, fallback: lg)
        )
    }

    /// Parses a server-emitted length (`"12px"`, `"0"`). Anything else — a
    /// unit native can't resolve, a negative number — reads as unset so the
    /// default applies.
    static func pixels(_ value: String?) -> CGFloat? {
        guard var text = value?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasSuffix("px") { text.removeLast(2) }
        guard let number = Double(text), number.isFinite, number >= 0 else { return nil }
        return CGFloat(number)
    }
}
