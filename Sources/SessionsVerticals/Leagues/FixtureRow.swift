import SwiftUI
import SessionsDesignSystem
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// One fixture in a league schedule — the cross-client match row, after
/// ScoreKeep's `MatchHistoryRowView`: two team lines, home first, each its
/// badge, its name and (once played) its number pinned to the trailing edge;
/// the winner's line emphasized with a small triangle; the set chips when
/// every set has a game; then the time and the location beneath. The rules
/// are the league match-row rules, shared with web and Android.
///
/// A fixture still to come that the viewer plays in ends in their "are you
/// playing?" answer, where a played game's score sits. The row only holds
/// the room for it: the buttons are drawn over the link by
/// ``SwiftUI/View/fixtureAnswerControl(_:onAnswer:)``, beside the row's one
/// accessibility element rather than inside it, as the web draws its chip
/// beside the row's link.
struct FixtureRow: View {
    let fixture: LeagueFixture
    /// The list groups rows under a day heading, so the meta line carries the
    /// time alone.
    var underDayHeader = false
    /// The viewer's answer state, from ``LeagueScheduleModel/viewerAnswer(for:now:)``.
    var answer: LeagueFixture.ViewerAnswer?

    @Environment(\.brandTheme) private var brand
    /// The ◀ is about the score's lowercase height: the body style's x-height,
    /// scaled with it.
    @ScaledMetric(relativeTo: .body) private var markerHeight: CGFloat = FixtureRow.scoreXHeight
    /// The team badges' column, scaled as ``TeamBadge`` scales: the set
    /// chips start past it, in the names' column.
    @ScaledMetric(relativeTo: .body) private var badgeColumn: CGFloat = TeamBadge.listSize

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            HStack(alignment: .center, spacing: SessionsSpacing.sm) {
                if let home = fixture.homeMark, let away = fixture.awayMark {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        teamLine(home, side: .home)
                        teamLine(away, side: .away)
                    }
                } else {
                    Text(fixture.title)
                        .font(SessionsTypography.rowTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let answer, answer.canRespond {
                    // The control's room, at its own size; the real buttons
                    // land on this anchor from outside the link.
                    FixtureRowAnswerButtons(answer: answer.answer, relayed: answer.relayed) { _ in }
                        .hidden()
                        .accessibilityHidden(true)
                        .anchorPreference(key: FixtureAnswerSlotKey.self, value: .bounds) { $0 }
                }
            }
            if !fixture.setScores.isEmpty {
                FixtureSetChips(sets: fixture.setScores, home: fixture.homeMark, away: fixture.awayMark)
                    // In the names' column: the leading one holds only the
                    // badges and the meta glyphs.
                    .padding(.leading, badgeColumn + TeamBadge.nameGap)
            }
            whenAndWhere
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .overlay(alignment: .leading) {
            if fixture.isViewerBooked {
                brand.radii.roundShape
                    .fill(brand.accentColor)
                    .frame(width: SessionsSpacing.xs)
                    .padding(.vertical, SessionsSpacing.md)
            }
        }
        // One summary element.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fixture.accessibilitySummary)
    }

    // MARK: Team lines

    /// The body style's x-height at the default text size — the score's
    /// lowercase height, which ``markerHeight`` scales from.
    static var scoreXHeight: CGFloat {
        #if canImport(UIKit)
        UIFont.preferredFont(
            forTextStyle: .body,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
        ).xHeight
        #else
        SessionsSpacing.sm
        #endif
    }

    private var score: (home: Int, away: Int)? { fixture.score }

    private func teamLine(_ team: TeamMark, side: ScoreSheet.Side) -> some View {
        let won = fixture.winningSide == side
        // Before a result both sides read alike; after it the loser recedes.
        let decided = fixture.winningSide != nil
        let color: Color = decided && !won ? .sessionsSubduedText : .primary
        let font = won ? SessionsTypography.rowTitleStrong : SessionsTypography.rowTitle
        return HStack(alignment: .firstTextBaseline, spacing: TeamBadge.nameGap) {
            identity(team, font: font, color: color)
            // Numbers pin to the trailing edge, one column down the list.
            Spacer(minLength: SessionsSpacing.sm)
            Group {
                if won, score != nil {
                    Image(systemName: "arrowtriangle.left.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(height: markerHeight)
                        .foregroundStyle(color)
                        .accessibilityHidden(true)
                }
                if let score {
                    Text("\(side == .home ? score.home : score.away)")
                        .font(font.monospacedDigit())
                        .foregroundStyle(color)
                } else if let mark = fixture.forfeitMark(for: side) {
                    // A forfeit's "W" or "FF" in the score's place and style;
                    // the label says who won by forfeit.
                    Text(Self.forfeitMarkText(mark))
                        .font(font)
                        .foregroundStyle(color)
                }
            }
        }
    }

    private func identity(_ team: TeamMark, font: Font, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: TeamBadge.nameGap) {
            TeamBadge(team)
            Text(team.name)
                .font(font)
                .foregroundStyle(color)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func forfeitMarkText(_ mark: LeagueFixture.ForfeitMark) -> String {
        switch mark {
        case .won: L10n.string("leagues.fixture.forfeitMark.won", table: .leagues)
        case .forfeited: L10n.string("leagues.fixture.forfeitMark.forfeited", table: .leagues)
        }
    }

    // MARK: Meta lines

    private var tag: (text: String, tone: StatusBadge.Tone)? { fixture.statusTag }

    private var when: String? { fixture.when(underDayHeader: underDayHeader) }

    /// When (the state's tag beside it), then where, each led by its glyph
    /// in the badges' column and packed tight under the team lines.
    private var whenAndWhere: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if when != nil || tag != nil {
                MatchMetaLine(systemImage: MatchMetaLine<Text>.whenSymbol) {
                    HStack(spacing: SessionsSpacing.sm) {
                        if let when {
                            Text(when)
                        }
                        if let tag {
                            StatusBadge(tag.text, tone: tag.tone)
                                .fixedSize()
                        }
                    }
                }
            }
            if let location = fixture.whereLine {
                MatchMetaLine(systemImage: MatchMetaLine<Text>.whereSymbol) {
                    Text(location)
                        .lineLimit(2)
                }
            }
        }
    }
}

extension LeagueFixture {
    /// Each side's number on a played match, when it has them.
    var score: (home: Int, away: Int)? {
        if case .final(let home?, let away?, _, _) = outcome { return (home, away) }
        return nil
    }

    /// The state's tag on a list's meta line: Forfeit, Postponed, Cancelled
    /// or Awaiting approval.
    var statusTag: (text: String, tone: StatusBadge.Tone)? {
        switch outcome {
        case .scheduled: nil
        case .postponed: (L10n.string("league.fixture.postponed"), .warning)
        case .cancelled: (L10n.string("league.fixture.cancelled"), .critical)
        case .forfeit: (L10n.string("league.fixture.forfeitShort"), .neutral)
        case .final(_, _, _, true): (L10n.string("league.fixture.pendingReview"), .warning)
        case .final: nil
        }
    }

    /// The result, then the date and place — the league match-row label
    /// rules, read by a list's row
    /// and by the fixture page's match card alike. It still says "vs":
    /// spoken, not drawn.
    var accessibilitySummary: String {
        var parts: [String] = []
        if let home = homeName, let away = awayName, let score {
            parts.append(L10n.format("leagues.fixture.a11y.score %@ %lld %@ %lld", table: .leagues, home, score.home, away, score.away))
        } else {
            parts.append(title)
        }
        let winner = winningSide.flatMap { $0 == .home ? homeName : awayName }
        switch (outcome, winner) {
        case (.forfeit, let name?):
            parts.append(L10n.format("leagues.fixture.a11y.wonByForfeit %@", table: .leagues, name))
        case (.final, let name?):
            parts.append(L10n.format("leagues.fixture.a11y.won %@", table: .leagues, name))
            if let statusTag { parts.append(statusTag.text) }
        default:
            if let statusTag { parts.append(statusTag.text) }
        }
        let place = [when(underDayHeader: false), whereLine].compactMap { $0 }
        parts.append(contentsOf: place)
        return parts.joined(separator: ". ")
    }
}

// MARK: - Team menus

/// What a side of a fixture's match card opens, from its badge, its name
/// or the small "…" on the badge: "View team" first — the side's team
/// sheet, its players and their answers — then "Add a substitute" where the
/// viewer may. The labels follow AGENTS.md's action-label rules.
struct FixtureTeamMenu {
    let onViewTeam: () -> Void
    var onAddSubstitute: (() -> Void)?

    @ViewBuilder
    var items: some View {
        Button(action: onViewTeam) {
            Label(L10n.string("leagues.fixture.teamMenu.viewTeam", table: .leagues), systemImage: "eye")
        }
        if let onAddSubstitute {
            Button(action: onAddSubstitute) {
                Label(L10n.string("leagues.substitute.add", table: .leagues), systemImage: "person.badge.plus")
            }
        }
    }
}

// MARK: - Answer control

/// Where ``FixtureRow`` keeps room for the answer buttons.
struct FixtureAnswerSlotKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The viewer's "are you playing?" as three round marks — ✓ playing,
/// ✕ not playing, ? unsure — as rings, the chosen one filled in. A group
/// VoiceOver names with the question; each mark says its answer and
/// whether it is the one chosen.
struct FixtureRowAnswerButtons: View {
    let answer: FixtureAnswer?
    let relayed: Bool
    let onAnswer: (FixtureAnswer) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FixtureAnswer.allCases, id: \.self) { option in
                let selected = answer == option
                Button {
                    guard !selected else { return }
                    onAnswer(option)
                } label: {
                    Image(systemName: Self.symbol(option, selected: selected))
                        .font(.title2)
                        .foregroundStyle(Self.tone(option))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityHint(selected && relayed ? L10n.string("leagues.answer.relayed", table: .leagues) : "")
            }
        }
        // Three tap targets beside the team names: they grow with the text,
        // but not past the size that still leaves the names room.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("leagues.answer.question", table: .leagues))
    }

    static func symbol(_ answer: FixtureAnswer, selected: Bool) -> String {
        let base = switch answer {
        case .playing: "checkmark.circle"
        case .notPlaying: "xmark.circle"
        case .unsure: "questionmark.circle"
        }
        return selected ? base + ".fill" : base
    }

    /// Green, orange-red and grey — the web's RSVP colours, from the tokens.
    static func tone(_ answer: FixtureAnswer) -> Color {
        switch answer {
        case .playing: .sessionsPositiveText
        case .notPlaying: .sessionsCriticalText
        case .unsure: .sessionsSubduedText
        }
    }
}

extension View {
    /// Draws a ``FixtureRow``'s answer buttons over the link that wraps it,
    /// on the room the row kept for them. Outside the link, so a tap answers
    /// rather than navigates and VoiceOver reaches each button after the
    /// row's own element. Draws nothing when `answer` takes no answer.
    func fixtureAnswerControl(
        _ answer: LeagueFixture.ViewerAnswer?,
        onAnswer: @escaping (FixtureAnswer) -> Void
    ) -> some View {
        overlayPreferenceValue(FixtureAnswerSlotKey.self, alignment: .topLeading) { anchor in
            if let anchor, let answer, answer.canRespond {
                GeometryReader { proxy in
                    let slot = proxy[anchor]
                    FixtureRowAnswerButtons(answer: answer.answer, relayed: answer.relayed, onAnswer: onAnswer)
                        .frame(width: slot.width, height: slot.height)
                        .offset(x: slot.minX, y: slot.minY)
                }
            }
        }
    }
}

/// Each set's points as a small stacked chip on a filled surface — a quiet
/// "S1" over home above away, each score after a short bar in its team's
/// colour, the set winner's in the strong weight on a light wash of its
/// team's colour — as ScoreKeep's `SetChipsRow` and `StackedScoreChip`.
/// Hidden from VoiceOver: the row's label carries the result.
struct FixtureSetChips: View {
    let sets: [LeagueFixture.SetScore]
    let home: TeamMark?
    let away: TeamMark?
    /// On a session page's cover (``SessionFixtureCover``): a translucent
    /// dark tile under the cover's light ink, not the brand's light surface.
    var onCover = false

    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme

    private var tile: AnyShapeStyle {
        onCover ? AnyShapeStyle(Color.black.opacity(0.28)) : AnyShapeStyle(brand.surfaceSecondaryBackground)
    }

    var body: some View {
        HStack(spacing: SessionsSpacing.xs) {
            ForEach(sets) { set in
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.format("leagues.fixture.setChip %lld", table: .leagues, set.number))
                        .font(SessionsTypography.captionSmall)
                        // Quieter than the scores: it only orders the chips.
                        .foregroundStyle(Color.sessionsSubduedText.opacity(0.6))
                        .padding(.horizontal, Self.washInset)
                    score(set.home, team: home, won: set.winner == .home)
                    score(set.away, team: away, won: set.winner == .away)
                }
                .padding(.horizontal, SessionsSpacing.sm - Self.washInset)
                .padding(.vertical, SessionsSpacing.xs)
                .background(
                    tile,
                    in: RoundedRectangle(cornerRadius: brand.radii.sm, style: .continuous)
                )
                .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }

    /// How far the winner's wash reaches past its bar and number.
    private static let washInset: CGFloat = 2

    /// The team's bar (neutral without colours), then the score in the body
    /// text colour; the set winner's in the strong weight, on a light wash
    /// of its team's colour (a neutral wash for a team with none), so who
    /// took each set reads at a glance. No accent.
    private func score(_ value: Int, team: TeamMark?, won: Bool) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            Capsule()
                .fill(team?.accent ?? Color.sessionsSubduedText)
                .frame(width: SessionsSpacing.xs, height: SessionsSpacing.md)
            Text("\(value)")
                .font(SessionsTypography.caption.weight(won ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(Color.primary)
        }
        .padding(.horizontal, Self.washInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if won {
                RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                    .fill((team?.accent ?? Color.sessionsSubduedText).opacity(colorScheme == .dark ? 0.32 : 0.2))
            }
        }
    }
}

/// ``FixtureRow``'s own layout — two badge-and-name lines, then the time and
/// location lines — with placeholders in the value positions.
struct FixtureRowSkeleton: View {
    @ScaledMetric(relativeTo: .body) private var badge: CGFloat = TeamBadge.listSize

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                line(16)
                line(13)
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                MatchMetaLine(systemImage: MatchMetaLine<Text>.whenSymbol) {
                    SkeletonText(characters: 8, font: SessionsTypography.caption)
                }
                MatchMetaLine(systemImage: MatchMetaLine<Text>.whereSymbol) {
                    SkeletonText(characters: 18, font: SessionsTypography.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .accessibilityHidden(true)
    }

    private func line(_ characters: Int) -> some View {
        HStack(spacing: TeamBadge.nameGap) {
            SkeletonView(cornerRadius: \.full).frame(width: badge, height: badge)
            SkeletonText(characters: characters, font: SessionsTypography.rowTitle)
        }
    }
}

extension View {
    /// A press and hold on a fixture's row: its match card, larger, as its
    /// page opens on it; under it Open game (the row's tap), then — while
    /// the viewer may answer — Playing, Absent and Unsure, the chosen one
    /// ticked, as the row's own marks give them.
    func fixturePeek(
        _ fixture: LeagueFixture,
        answer: LeagueFixture.ViewerAnswer?,
        open: @escaping () -> Void,
        onAnswer: @escaping (FixtureAnswer) -> Void
    ) -> some View {
        sessionsPeek {
            Button(action: open) {
                Label(L10n.string("league.standings.form.openGame"), systemImage: "sportscourt")
            }
            if let answer, answer.canRespond {
                Section(L10n.string("leagues.answer.question", table: .leagues)) {
                    ForEach(FixtureAnswer.allCases, id: \.self) { option in
                        Button {
                            guard answer.answer != option else { return }
                            onAnswer(option)
                        } label: {
                            Label(option.label, systemImage: answer.answer == option ? "checkmark" : option.systemImage)
                        }
                    }
                }
            }
        } preview: {
            FixtureMatchCard(fixture: fixture)
                .padding(SessionsSpacing.md)
        }
    }
}
