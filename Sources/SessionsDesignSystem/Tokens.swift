import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum SessionsTypography {
    public static let pageTitle = Font.largeTitle.weight(.bold)
    public static let sectionTitle = Font.title3.weight(.semibold)
    /// A business or person name on a hero or profile header.
    public static let heroTitle = Font.title2.weight(.bold)
    /// A title set over a full-bleed photo (a session's cover), a size up
    /// from `heroTitle` because the photo is the page's opening.
    public static let coverTitle = Font.title.weight(.bold)
    /// Running prose at reading size: a description or a paragraph.
    public static let body = Font.body
    public static let rowTitle = Font.body.weight(.medium)
    public static let rowTitleStrong = Font.body.weight(.semibold)
    public static let rowSubtitle = Font.subheadline
    public static let caption = Font.caption
    /// The smallest label, such as a set chip's "S1" title.
    public static let captionSmall = Font.caption2
    /// Large numeric display used for metric tiles and progress rings.
    public static let numberLarge = Font.system(.title, design: .rounded).weight(.bold)
    public static let numberMedium = Font.system(.title3, design: .rounded).weight(.semibold)
    /// The large symbol over a confirmation or empty screen ("You're booked").
    /// Pair with `.imageScale(.large)`; it scales with Dynamic Type, which a
    /// `.system(size:)` literal does not.
    public static let heroSymbol = Font.largeTitle.weight(.regular)
    /// The one headline a self check-in kiosk shows across a room ("Check
    /// in", "You're checked in"). A fixed size on purpose: a kiosk is read
    /// from a few steps away on a tablet nobody personalises, not held close.
    public static let kioskDisplay = Font.system(size: 56, weight: .bold, design: .default)
    /// A kiosk's pairing code, typed by staff from across the counter.
    public static let kioskCode = Font.system(size: 88, weight: .bold, design: .monospaced)
    /// The headline of a sign-in step, a size up from a page title's weight of
    /// hierarchy because the step has only the one thing to say.
    public static let signInTitle = Font.title.weight(.bold)
    /// A digit in a sign-in code's box. Monospaced digits so a row of them
    /// doesn't shimmer as it fills.
    public static let codeDigit = Font.system(.title, design: .rounded).weight(.semibold).monospacedDigit()
    /// A discount code as it is typed into checkout's code sheet: big,
    /// monospaced and semibold, so a code reads as a code (`SPRING`).
    public static let codeEntry = Font.system(.title2, design: .monospaced).weight(.semibold)
    /// A gift card code as it is typed: a step down from ``codeEntry``, as
    /// the code is longer.
    public static let codeEntryCompact = Font.system(.title3, design: .monospaced).weight(.semibold)
    /// An applied code on its checkout row (`SPRING`, `•••• 32J4`).
    public static let codeApplied = Font.system(.subheadline, design: .monospaced).weight(.semibold)
}

/// The self check-in kiosk's type sizes, in points on a tablet, read from a
/// step away rather than held close. A phone draws them at ``compactScale``.
/// The kiosk resolves them through the business's brand fonts (`kioskFont`).
public enum KioskTypeScale {
    /// The one headline a screen shows ("Check in", "You're checked in").
    public static let display: CGFloat = 64
    /// A screen title ("Scan your code").
    public static let title: CGFloat = 44
    /// A card title, a big time.
    public static let headline: CGFloat = 30
    /// Everything a person reads.
    public static let body: CGFloat = 22
    /// Help lines and captions; never smaller.
    public static let secondary: CGFloat = 18
    /// A phone's share of the tablet size.
    public static let compactScale: CGFloat = 0.75
    /// The least size of a bold line on the accent: WCAG large text (14pt
    /// bold), which a strong accent's ink only clears at 3:1.
    public static let largeTextOnAccent: CGFloat = 18.66
}

public enum SessionsSpacing {
    /// A hairline gap: a line under its title, a chip's inset, a ring.
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

// Corner radii are not here: they follow the business's brand, so they live on
// `BrandTheme.radii` (see `BrandRadii`) and are read from the environment.

// MARK: - Cross-platform semantic colors
//
// These resolve to the platform's adaptive system colors so the design
// system compiles (and unit-tests) on macOS as well as iOS. They are the
// neutral fallbacks `BrandTheme` returns when a business hasn't published a
// matching `--sessions-*` token.

public extension Color {
    static var sessionsAccent: Color { .accentColor }

    static var sessionsBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .systemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color.white
        #endif
    }

    static var sessionsSecondaryBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .underPageBackgroundColor)
        #else
        Color.gray.opacity(0.12)
        #endif
    }

    static var sessionsTertiaryBackground: Color {
        #if canImport(UIKit)
        Color(uiColor: .tertiarySystemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.gray.opacity(0.18)
        #endif
    }

    static var sessionsSubduedText: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondaryLabel)
        #elseif canImport(AppKit)
        Color(nsColor: .secondaryLabelColor)
        #else
        Color.secondary
        #endif
    }

    static var sessionsSeparator: Color {
        #if canImport(UIKit)
        Color(uiColor: .separator)
        #elseif canImport(AppKit)
        Color(nsColor: .separatorColor)
        #else
        Color.gray.opacity(0.3)
        #endif
    }

    /// Error copy, destructive fills and sold-out notes. Tuned per scheme so
    /// text clears 4.5:1 on the system backgrounds (the system `.red` does
    /// not in light mode). `BrandTheme.criticalColor` falls back to it.
    static var sessionsCriticalText: Color {
        adaptive(light: (0xB4, 0x23, 0x18), dark: (0xFF, 0x6B, 0x6B))
    }

    /// Success copy and positive pills. See ``sessionsCriticalText``.
    static var sessionsPositiveText: Color {
        adaptive(light: (0x1A, 0x73, 0x3A), dark: (0x4C, 0xC3, 0x8A))
    }

    /// The fill behind white text on a destructive button — darker than
    /// ``sessionsCriticalText`` in dark mode so the label keeps 4.5:1.
    static var sessionsCriticalFill: Color {
        adaptive(light: (0xB4, 0x23, 0x18), dark: (0xC4, 0x32, 0x28))
    }

    /// "Few spots left", pending and attention states — the amber between
    /// neutral and critical. Use it where a view reached for `.orange`.
    static var sessionsWarningText: Color {
        adaptive(light: (0x9A, 0x55, 0x00), dark: (0xF5, 0xB0, 0x4C))
    }

    /// Milestone badges (a person's 1st or 50th session). The web's
    /// `--_qui-color-text-celebration`: violet-700 on light, the `Tag`
    /// fallback on dark.
    static var sessionsCelebrationText: Color {
        adaptive(light: (0x6D, 0x28, 0xD9), dark: (0xD1, 0x8B, 0xFF))
    }

    /// The fill behind an avatar, image or seat that sits on a photo or a
    /// coloured hero — the one place a view needs "white on anything".
    static var sessionsOnMedia: Color { Color(white: 1) }

    private static func adaptive(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        func rgb(_ c: (Int, Int, Int)) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat(c.0) / 255, CGFloat(c.1) / 255, CGFloat(c.2) / 255)
        }
        let l = rgb(light), d = rgb(dark)
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? d : l
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? d : l
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        return Color(red: l.0, green: l.1, blue: l.2)
        #endif
    }
}
