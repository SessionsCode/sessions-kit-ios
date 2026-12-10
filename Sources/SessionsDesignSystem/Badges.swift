import SwiftUI

/// A small pill label (round with the brand's corners) used for prices, counts, and inline tags.
public struct Pill: View {
    @Environment(\.brandTheme) private var brand

    private let text: String
    private let systemImage: String?
    private let tint: Color?
    private let prominent: Bool

    public init(
        _ text: String,
        systemImage: String? = nil,
        tint: Color? = nil,
        prominent: Bool = false
    ) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
        self.prominent = prominent
    }

    public var body: some View {
        let color = tint ?? brand.accentColor
        // The label is ink on the 14% tint, so an untinted pill reads the
        // accent's text form; the fill stays the accent itself.
        let ink = tint ?? brand.accentTextColor
        Label {
            Text(text)
        } icon: {
            if let systemImage {
                Image(systemName: systemImage)
            }
        }
        .labelStyle(.titleAndIcon)
        .font(SessionsTypography.caption.weight(.semibold))
        .foregroundStyle(prominent ? .white : ink)
        .padding(.horizontal, SessionsSpacing.sm)
        .padding(.vertical, SessionsSpacing.xs)
        .background(
            prominent ? AnyShapeStyle(color) : AnyShapeStyle(color.opacity(0.14)),
            in: brand.radii.roundShape
        )
    }
}

/// Semantic status indicator with a leading dot (or icon). Use `Tone` to map
/// domain states (confirmed, waitlisted, expired, …) onto consistent colors.
public struct StatusBadge: View {
    public enum Tone: Sendable {
        case neutral
        case positive
        case warning
        case critical
        case accent
        /// A milestone worth marking (a person's 1st, 10th, 50th session) —
        /// the web `Tag`'s `celebration` tone.
        case celebration

        public var color: Color {
            switch self {
            case .neutral: return .sessionsSubduedText
            case .positive: return .sessionsPositiveText
            case .warning: return .orange
            case .critical: return .sessionsCriticalText
            case .accent: return .accentColor
            case .celebration: return .sessionsCelebrationText
            }
        }
    }

    @Environment(\.brandTheme) private var brand

    private let text: String
    private let tone: Tone
    private let systemImage: String?
    private let filled: Bool
    private let imageAtEnd: Bool

    /// `systemImage` replaces the dot, as a web `Tag`'s `icon` does.
    /// `filled` draws an accent badge in the accent itself with its on-accent
    /// label — a schedule row the viewer has booked.
    public init(_ text: String, tone: Tone = .neutral, systemImage: String? = nil, filled: Bool = false, imageAtEnd: Bool = false) {
        self.text = text
        self.tone = tone
        self.systemImage = systemImage
        self.filled = filled && tone == .accent
        self.imageAtEnd = imageAtEnd && systemImage != nil
    }

    /// "Booked ✓": a held place, quiet, its check after the word — no tone,
    /// which a brand's themed surface can't be trusted to carry. The web
    /// sheet's and Android's booked tag.
    public static func booked(_ text: String) -> StatusBadge {
        // The web `Tag`'s `SuccessIcon`: an outlined circle with a check, in
        // the label's own ink and weight — never a filled disc, which at a
        // caption's size reads as a grey blot beside the word.
        StatusBadge(text, tone: .neutral, systemImage: "checkmark.circle", imageAtEnd: true)
    }

    public var body: some View {
        let color = tone == .accent ? brand.accentColor : tone.color
        // The accent tone's label is the accent as ink, the same as the web
        // `Tag`'s, so a pale brand's badge still clears AA.
        let ink = filled ? brand.accentOnColor : tone == .accent ? brand.accentTextColor : tone.color
        HStack(spacing: SessionsSpacing.xs) {
            if imageAtEnd {
                Text(text)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(ink)
            }
            if let systemImage {
                Image(systemName: systemImage)
                    // Sized to the caption it sits beside, so its stroke
                    // matches the word's rather than looking heavier.
                    .font(SessionsTypography.caption.weight(.semibold))
                    .imageScale(.small)
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
            } else {
                brand.radii.roundShape
                    .fill(filled ? ink : color)
                    .frame(width: 6, height: 6)
            }
            if !imageAtEnd {
                Text(text)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(ink)
            }
        }
        .padding(.horizontal, SessionsSpacing.sm)
        .padding(.vertical, SessionsSpacing.xs)
        .background(filled ? color : color.opacity(0.12), in: brand.radii.roundShape)
    }
}
