import SwiftUI

/// What a team's badge draws: its abbreviation on its own colours — a
/// `Competitor`'s `abbreviation` and `colors { values textColors on }`. A team
/// with no colours gets the neutral treatment, never a colour nobody chose.
public struct TeamMark: Sendable, Hashable {
    public let name: String
    public let abbreviation: String
    /// The team's identity colours, `#rrggbb`, in order.
    public let colors: [String]
    /// The ink the team picked for text on its colours, main colour first.
    public let textColors: [String]
    /// The server's legible ink for the dominant colour, when none was picked.
    public let ink: String?

    public init(name: String, abbreviation: String?, colors: [String] = [], textColors: [String] = [], ink: String? = nil) {
        self.name = name
        let trimmed = abbreviation?.trimmingCharacters(in: .whitespaces) ?? ""
        self.abbreviation = trimmed.isEmpty ? String(name.prefix(1)).uppercased() : trimmed
        self.colors = colors
        self.textColors = textColors
        self.ink = ink
    }

    /// The colours that parse; empty means the neutral badge and bar.
    public var fills: [Color] { colors.compactMap { Color(hex: $0) } }

    public var isNeutral: Bool { fills.isEmpty }

    /// The team's own colour for a small mark (a set chip's bar), or nil
    /// for the neutral one.
    public var accent: Color? { fills.first }

    /// The text colour on the fill, or nil for the neutral badge.
    public var inkColor: Color? {
        guard !isNeutral else { return nil }
        return Color(hex: textColors.first) ?? Color(hex: ink) ?? .sessionsOnMedia
    }
}

public extension TeamMark {
    /// The web's `hashCode(name) % 16` — the ``AvatarPalette`` slot a team lands on.
    static func paletteIndex(for name: String) -> Int {
        AvatarPalette.slot(for: name)
    }

    /// The hashed backdrop and its ink against the brand's accent — the web
    /// `Avatar`'s `avatarColors`, shared with a person's initials avatar.
    func hashedColors(accentHex: String?) -> (fill: Color, ink: Color) {
        AvatarPalette.colors(seed: name, accentHex: accentHex)
    }
}

/// A team's round badge at list size: its abbreviation on its own colours,
/// the look of ScoreKeep's `TeamBadgeView`. Decorative — the row it sits in
/// names the team.
public struct TeamBadge: View {
    private let mark: TeamMark
    private let font: Font

    @Environment(\.brandTheme) private var brand
    @ScaledMetric private var size: CGFloat

    /// The badge's width at the default text size, scaled with the body
    /// style — also the width of a match row's meta glyph column.
    public static let listSize: CGFloat = SessionsSpacing.xl

    /// The gap between a badge and its team's name — and between a meta
    /// line's glyph and its text, so both start in one column.
    public static let nameGap: CGFloat = SessionsSpacing.sm

    /// The badge's width at the default text size on a match card's
    /// two-up header, where each side's badge leads its column.
    public static let heroSize: CGFloat = 52

    /// A badge at `size` (scaled with the body style), its abbreviation in
    /// `font`: the list size and the smallest caption by default; a match
    /// card's header passes ``heroSize`` and a heavier role.
    public init(
        _ mark: TeamMark,
        size: CGFloat = TeamBadge.listSize,
        font: Font = SessionsTypography.captionSmall.weight(.heavy)
    ) {
        self.mark = mark
        self.font = font
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    public var body: some View {
        let hashed = mark.isNeutral ? mark.hashedColors(accentHex: brand.accentHex) : nil
        Text(mark.abbreviation)
            .font(font)
            .foregroundStyle(hashed?.ink ?? mark.inkColor ?? Color.sessionsSubduedText)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(SessionsSpacing.xs)
            .frame(width: size, height: size)
            .background(fill, in: Circle())
            .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        let fills = mark.fills
        switch fills.count {
        case 0:
            // No colours picked: the web `TeamAvatar`'s hashed backdrop, so
            // each team still reads as its own rather than one grey for all.
            return AnyShapeStyle(mark.hashedColors(accentHex: brand.accentHex).fill)
        case 1: return AnyShapeStyle(fills[0])
        default: return AnyShapeStyle(LinearGradient(colors: fills, startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

/// A fixture's two sides as list lines — badge and name, home first — for a
/// row with no numbers (the account schedule's league bookings).
public struct TeamMatchupLines: View {
    private let home: TeamMark
    private let away: TeamMark

    public init(home: TeamMark, away: TeamMark) {
        self.home = home
        self.away = away
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            line(home)
            line(away)
        }
    }

    private func line(_ mark: TeamMark) -> some View {
        HStack(spacing: TeamBadge.nameGap) {
            TeamBadge(mark)
            Text(mark.name)
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One of a match row's meta lines under the team lines — when, or where —
/// led by a small glyph in the caption's subdued colour at the trailing end
/// of a column exactly as wide as ``TeamBadge``, so the text starts where the
/// team names start (the league match rows' meta lines).
/// The glyph is decorative: the row's own label says when and where.
public struct MatchMetaLine<Content: View>: View {
    /// The clock, for when.
    public static var whenSymbol: String { "clock" }
    /// The pin, for where.
    public static var whereSymbol: String { "mappin" }

    private let systemImage: String
    private let content: Content

    @ScaledMetric(relativeTo: .body) private var column: CGFloat = TeamBadge.listSize

    public init(systemImage: String, @ViewBuilder content: () -> Content) {
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        // On the text's first baseline, so a place that wraps keeps its pin
        // on the first line rather than between the two. The glyph is set as
        // text so it carries a real baseline through its column frame.
        HStack(alignment: .firstTextBaseline, spacing: TeamBadge.nameGap) {
            Text(Image(systemName: systemImage))
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                // At the column's trailing end, just before the text with
                // the badges' name gap between; the text stays in the names'
                // column.
                .frame(width: column, alignment: .trailing)
                .accessibilityHidden(true)
            content
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
    }
}

public extension MatchMetaLine where Content == Text {
    init(systemImage: String, _ text: String) {
        self.init(systemImage: systemImage) { Text(text) }
    }
}
