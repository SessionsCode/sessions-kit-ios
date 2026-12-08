import SwiftUI

/// Where Sessions Kit's screens take their look from.
///
/// Whichever source you pick, every Sessions screen — the schedule, the
/// session and product sheets, checkout and the account — follows it, because
/// each becomes the same brand tokens the Sessions apps and web embeds read.
/// Text on the accent is always picked to read at 4.5:1.
///
/// ```swift
/// WindowGroup { RootView() }
///     .sessions(business: "your-handle", theme: .app)
/// ```
public enum SessionsTheme: Sendable, Hashable {
    /// The business's own Sessions brand — its accent, surfaces, corners and
    /// fonts, and its light or dark scheme — exactly as its Sessions page and
    /// web embeds show it. The default.
    case business
    /// Your app's look: its `AccentColor`, the system grouped backgrounds,
    /// the system font in the environment's `fontDesign`, Dynamic Type, and
    /// the system's light or dark appearance.
    case app
    /// Your own values. Anything left `nil` follows your app, as ``app``
    /// does.
    case custom(
        accent: Color,
        background: Color? = nil,
        surface: Color? = nil,
        text: Color? = nil,
        corners: Corners = .rounded,
        font: Font = .system
    )

    /// How round the corners of cards, buttons, fields and sheets are.
    public enum Corners: Sendable, Hashable {
        /// Square corners everywhere, pills included.
        case square
        /// The Sessions default.
        case rounded
        /// Fully round buttons and fields; rounded cards.
        case pill
        /// Buttons at this radius, in points; the rest of the scale follows.
        case radius(CGFloat)
    }

    /// The typeface Sessions' text uses.
    public enum Font: Sendable, Hashable {
        /// The system font (SF Pro).
        case system
        /// SF Pro Rounded.
        case rounded
        /// New York.
        case serif
        /// A font family your app bundles and registers, by family name, for
        /// headings and brand text. Body text stays in the system font.
        case custom(String)
    }
}

public extension View {
    /// Sets where the Sessions screens inside this view take their look from,
    /// over the `theme:` of the enclosing `.sessions(…)`.
    func sessionsTheme(_ theme: SessionsTheme) -> some View {
        environment(\.kitThemeOverride, theme)
    }
}

extension EnvironmentValues {
    /// A `.sessionsTheme(_:)` set on a view, over the configuration's theme.
    @Entry var kitThemeOverride: SessionsTheme? = nil
}
