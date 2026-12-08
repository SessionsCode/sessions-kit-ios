import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// The metrics every standings table shares, so the pinned team column, the
/// scrolling stat columns and their skeleton keep one row height.
struct StandingsMetrics: DynamicProperty {
    @ScaledMetric(relativeTo: .subheadline) var rowHeight: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) var headerHeight: CGFloat = 32
    /// The team mark's width, its place badge overhanging the corner.
    @ScaledMetric(relativeTo: .subheadline) var markSize: CGFloat = 32
    @ScaledMetric(relativeTo: .caption2) var placeSize: CGFloat = 16
    @ScaledMetric(relativeTo: .subheadline) var statWidth: CGFloat = 36
    @ScaledMetric(relativeTo: .caption2) var dotSize: CGFloat = 18
    @ScaledMetric(relativeTo: .subheadline) var minTeamWidth: CGFloat = 128

    static let dotSpacing: CGFloat = 3
    /// Space after the last column, so PTS or Form never meets the edge.
    static let endPadding: CGFloat = 14

    /// Each dot's tap target: the dot and its spacing, never under 24pt.
    var dotSlot: CGFloat { max(24, dotSize + Self.dotSpacing) }

    var formWidth: CGFloat { dotSlot * 5 }

    /// Every stat column plus Form, with the side paddings.
    func statsWidth(columns: Int, form: Bool) -> CGFloat {
        CGFloat(columns) * statWidth
            + (form ? SessionsSpacing.md + formWidth : 0)
            + Self.endPadding
    }
}

/// A team's mark, the badge the match rows draw, with its place in a small
/// round badge on the lower trailing edge: surface fill and a hairline, or
/// the accent on the viewer's row. Decorative — the name beside it says
/// "Place 4, The Digletts".
struct StandingsTeamMark: View {
    let mark: TeamMark
    let rank: Int
    let isViewers: Bool

    @Environment(\.brandTheme) private var brand
    private let metrics = StandingsMetrics()

    init(mark: TeamMark, rank: Int, isViewers: Bool) {
        self.mark = mark
        self.rank = rank
        self.isViewers = isViewers
    }

    var body: some View {
        TeamBadge(mark, size: 32)
            .overlay(alignment: .bottomTrailing) {
                Text(verbatim: StandingsFormat.number(rank))
                    .font(SessionsTypography.captionSmall.weight(.bold).monospacedDigit())
                    .foregroundStyle(isViewers ? brand.accentOnColor : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 3)
                    .frame(minWidth: metrics.placeSize, minHeight: metrics.placeSize)
                    .background(isViewers ? brand.accentColor : brand.surfacePrimaryBackground, in: brand.radii.roundShape)
                    .overlay {
                        if !isViewers {
                            brand.radii.roundShape.stroke(Color.sessionsSeparator, lineWidth: 0.5)
                        }
                    }
                    .fixedSize()
                    .offset(x: 4, y: 4)
            }
            .frame(width: metrics.markSize, height: metrics.markSize)
            .accessibilityHidden(true)
    }
}

/// One division's full table: a pinned mark + Team column, and the server's
/// stat columns (then Form) scrolling sideways beside it when they don't fit.
/// Each row's height comes from its pinned cell (a name may wrap to two
/// lines), and the tint bands and dividers are drawn once, full width, behind
/// both halves, so a row reads as one band.
struct StandingsTable: View {
    let standings: [LeagueDivision.Standing]
    let shape: StandingsTableShape
    /// Rows tinted as the viewer's.
    let highlighted: Set<ID>
    /// The highlighted rows are the viewer's own team: VoiceOver says so.
    var highlightIsViewers = true
    /// The highlighted teams' names open their team page.
    var linksHighlightedTeams = true
    /// Another team's name was tapped (e.g. to filter the schedule); nil
    /// leaves other names plain.
    var onSelectTeam: ((LeagueDivision.Standing) -> Void)? = nil
    /// The viewer's teams, for which form dots offer "Open game"; the
    /// highlighted rows when nil.
    var viewerTeamIds: Set<ID>? = nil

    @Environment(\.brandTheme) private var brand
    @State private var width: CGFloat = 0
    /// Each pinned cell's natural height, by team.
    @State private var cellHeights: [ID: CGFloat] = [:]
    /// The stats have scrolled under the pinned edge.
    @State private var scrolled = false
    /// More columns wait past the trailing edge.
    @State private var moreToTheRight = false
    /// The game a form dot's "Open game" pushed.
    @State private var openingGame: OpenedGame?
    /// The viewer's team page, opened from a row's VoiceOver activation.
    @State private var openingTeam: OpenedGame?
    private let metrics = StandingsMetrics()

    private var statsWidth: CGFloat { metrics.statsWidth(columns: shape.columns.count, form: true) }
    /// The columns up to and including PTS, which must show unscrolled.
    private var widthThroughPoints: CGFloat {
        guard let index = shape.columns.firstIndex(of: .points) else { return 0 }
        return CGFloat(index + 1) * metrics.statWidth + Self.fadeClearance
    }

    /// Everything fits: the team column takes the rest. Otherwise ~44% of
    /// the table, less if PTS would be cut, never under the minimum, and the
    /// stats scroll.
    private var teamWidth: CGFloat {
        if width - statsWidth >= metrics.minTeamWidth { return width - statsWidth }
        return max(metrics.minTeamWidth, min(width * 0.44, width - widthThroughPoints))
    }

    /// The "more this way" edge, as the web table's: a surface fade over the
    /// cut column and a soft shade at the very edge.
    private static let fadeWidth = SessionsSpacing.xl
    /// How far into the fade PTS may sit and still read whole.
    private static let fadeClearance = SessionsSpacing.sm
    private var overflows: Bool { width > 0 && teamWidth + statsWidth > width + 0.5 }

    private func height(_ standing: LeagueDivision.Standing) -> CGFloat {
        max(metrics.rowHeight, cellHeights[standing.teamId] ?? 0)
    }

    var body: some View {
        SessionsCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    pinnedColumn
                        .frame(width: teamWidth)
                    ScrollView(.horizontal, showsIndicators: false) {
                        statsColumns
                            .background(alignment: .leading) { columnTargets }
                    }
                    // A scroll comes to rest on a column's edge, so no half
                    // digit sits against the pinned column.
                    .scrollTargetBehavior(.viewAligned)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollEdgeEffectHidden(true, for: .horizontal)
                    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.x > 0.5 } action: { _, now in
                        scrolled = now
                    }
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 0.5
                    } action: { _, now in
                        moreToTheRight = now
                    }
                    // Nothing scrolled shows beside the pinned edge.
                    .clipped()
                    .overlay(alignment: .leading) {
                        if overflows { pinnedEdge }
                    }
                    // A column cut by the card's edge fades out, so it reads
                    // as "more this way" rather than a clipped digit.
                    .overlay(alignment: .trailing) {
                        ZStack(alignment: .trailing) {
                            LinearGradient(
                                colors: [brand.surfacePrimaryBackground.opacity(0), brand.surfacePrimaryBackground.opacity(0.9)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            LinearGradient(
                                colors: [Color.primary.opacity(0), Color.primary.opacity(0.1)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: SessionsSpacing.lg)
                        }
                        .frame(width: Self.fadeWidth)
                        .opacity(moreToTheRight ? 1 : 0)
                        .animation(.easeOut(duration: 0.15), value: moreToTheRight)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .background(alignment: .top) { rowBands }
                if standings.isEmpty {
                    Divider()
                    Text(L10n.string("league.standings.empty"))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // The edge fade, the viewer's band and the pinned shadow keep to
            // the card's own corners.
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
        .navigationDestination(item: $openingGame) { game in
            FixtureView(fixtureId: game.id, title: game.title)
        }
        .navigationDestination(item: $openingTeam) { team in
            TeamView(teamId: team.id, name: team.title)
        }
    }

    struct OpenedGame: Hashable, Identifiable {
        let id: ID
        let title: String
    }

    /// One invisible target per column, for the scroll to snap to.
    private var columnTargets: some View {
        HStack(spacing: 0) {
            ForEach(shape.columns, id: \.self) { _ in
                Color.clear.frame(width: metrics.statWidth)
            }
            Color.clear.frame(width: SessionsSpacing.md + metrics.formWidth + StandingsMetrics.endPadding)
        }
        .scrollTargetLayout()
        .accessibilityHidden(true)
    }

    /// A hairline, and a soft shadow once the stats slide under it.
    private var pinnedEdge: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color.sessionsSeparator)
                .frame(width: 0.5)
            LinearGradient(
                colors: [Color.primary.opacity(0.12), Color.primary.opacity(0)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: SessionsSpacing.sm)
            .opacity(scrolled ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: scrolled)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The dividers and the viewer's tint, each one full-width shape per row;
    /// the viewer's row also gets a 3pt accent bar on its leading edge.
    private var rowBands: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: metrics.headerHeight)
            ForEach(standings) { standing in
                Divider()
                Rectangle()
                    .fill(tint(standing))
                    .overlay(alignment: .leading) {
                        if highlighted.contains(standing.teamId) {
                            Rectangle().fill(brand.accentColor).frame(width: 3)
                        }
                    }
                    .frame(height: height(standing))
            }
        }
        .accessibilityHidden(true)
    }

    private func tint(_ standing: LeagueDivision.Standing) -> Color {
        highlighted.contains(standing.teamId) ? brand.accentColor.opacity(0.1) : .clear
    }

    /// Room for the divider the bands draw, so both halves step with them.
    private var dividerSpace: some View {
        Divider().opacity(0).accessibilityHidden(true)
    }

    private var pinnedColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: SessionsSpacing.sm) {
                // "#" sits above the marks.
                Text(StandingsFormat.rankAbbreviation)
                    .frame(width: metrics.markSize, alignment: .center)
                    .accessibilityLabel(StandingsFormat.rankName)
                Text(L10n.string("league.standings.team"))
                Spacer(minLength: 0)
            }
            .standingsHeader()
            .padding(.leading, SessionsSpacing.md)
            .frame(height: metrics.headerHeight)
            ForEach(standings) { standing in
                dividerSpace
                pinnedCell(standing)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cellHeights[standing.teamId] = $0 }
                    .frame(height: height(standing))
                    .modifier(rowAccessibility(standing))
            }
        }
    }

    /// Mark, then the name (two lines before it ellipsizes).
    private func pinnedCell(_ standing: LeagueDivision.Standing) -> some View {
        let isViewers = highlighted.contains(standing.teamId)
        return HStack(spacing: SessionsSpacing.sm) {
            StandingsTeamMark(mark: standing.mark, rank: standing.rank, isViewers: isViewers)
            teamName(standing)
            Spacer(minLength: 0)
        }
        .padding(.leading, SessionsSpacing.md)
        .padding(.trailing, SessionsSpacing.sm)
        .padding(.vertical, SessionsSpacing.sm)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The whole row as one VoiceOver element on its pinned cell: place,
    /// name, You, every shown column by name; activating it does what the
    /// name does, and each form dot is a custom action after the summary.
    /// The stats half is hidden from VoiceOver.
    private func rowAccessibility(_ standing: LeagueDivision.Standing) -> StandingsRowAccessibility {
        let isViewers = highlighted.contains(standing.teamId)
        let activate: (() -> Void)? = if isViewers, linksHighlightedTeams {
            { openingTeam = OpenedGame(id: standing.teamId, title: standing.teamName) }
        } else if !isViewers, let onSelectTeam {
            { onSelectTeam(standing) }
        } else {
            nil
        }
        return StandingsRowAccessibility(
            label: StandingsFormat.rowAccessibilityLabel(
                standing,
                columns: shape.columns,
                unit: shape.scoreUnit,
                isViewers: highlightIsViewers && isViewers
            ),
            activate: activate,
            dots: standing.form.suffix(5).map { game in
                (
                    StandingsFormat.formAccessibilityLabel(game, shape: shape),
                    canOpen(game, in: standing) ? { open(game, from: standing) } : {}
                )
            }
        )
    }

    private func canOpen(_ game: StandingsFormGame, in standing: LeagueDivision.Standing) -> Bool {
        StandingsFormat.canOpenGame(game, rowTeamId: standing.teamId, viewerTeamIds: viewerTeamIds ?? highlighted)
    }

    private func open(_ game: StandingsFormGame, from standing: LeagueDivision.Standing) {
        guard let sessionId = game.sessionId else { return }
        openingGame = OpenedGame(
            id: sessionId,
            title: String(format: L10n.string("league.fixture.versus %@ %@"), standing.teamName, game.opponentName ?? "")
        )
    }

    @ViewBuilder
    private func teamName(_ standing: LeagueDivision.Standing) -> some View {
        // The viewer's own name is semibold primary; another team's name
        // that opens something reads as a link.
        let isViewers = highlighted.contains(standing.teamId)
        let label = Text(standing.teamName)
            .font(isViewers ? SessionsTypography.rowSubtitle.weight(.semibold) : SessionsTypography.rowSubtitle)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if isViewers, linksHighlightedTeams {
            VerticalsLink(.team(id: standing.teamId, name: standing.teamName)) {
                label.foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
        } else if !isViewers, let onSelectTeam {
            Button { onSelectTeam(standing) } label: {
                label.foregroundStyle(brand.accentTextColor)
            }
            .buttonStyle(.plain)
        } else {
            label.foregroundStyle(.primary)
        }
    }

    private var statsColumns: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(shape.columns, id: \.self) { column in
                    Text(StandingsFormat.abbreviation(column, unit: shape.scoreUnit))
                        .frame(width: metrics.statWidth, alignment: .trailing)
                        .accessibilityLabel(StandingsFormat.name(column, unit: shape.scoreUnit))
                }
                Text(StandingsFormat.formAbbreviation)
                    .frame(width: metrics.formWidth, alignment: .leading)
                    .padding(.leading, SessionsSpacing.md)
                    .accessibilityLabel(StandingsFormat.formName)
            }
            .standingsHeader()
            .padding(.trailing, StandingsMetrics.endPadding)
            .frame(height: metrics.headerHeight)
            ForEach(standings) { standing in
                dividerSpace
                HStack(spacing: 0) {
                    ForEach(shape.columns, id: \.self) { column in
                        Text(verbatim: StandingsFormat.cell(column, standing))
                            .font(column == .points
                                ? SessionsTypography.rowSubtitle.weight(.semibold).monospacedDigit()
                                : SessionsTypography.rowSubtitle.monospacedDigit())
                            .frame(width: metrics.statWidth, alignment: .trailing)
                    }
                    StandingsFormDots(
                        form: standing.form,
                        team: (standing.teamName, standing.mark),
                        shape: shape,
                        size: metrics.dotSize,
                        slot: metrics.dotSlot,
                        canOpen: { canOpen($0, in: standing) },
                        onOpen: { open($0, from: standing) }
                    )
                    .frame(width: metrics.formWidth, alignment: .leading)
                    .padding(.leading, SessionsSpacing.md)
                }
                .padding(.trailing, StandingsMetrics.endPadding)
                .frame(height: height(standing))
            }
        }
        // Each row reads as one element on the pinned side.
        .accessibilityHidden(true)
    }
}

/// A standings row as one VoiceOver element: its summary, its name's action,
/// and a custom action per form dot.
struct StandingsRowAccessibility: ViewModifier {
    let label: String
    let activate: (() -> Void)?
    let dots: [(String, () -> Void)]

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(activate == nil ? [] : .isButton)
            .accessibilityAction { activate?() }
            .accessibilityActions {
                ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                    Button(dot.0, action: dot.1)
                }
            }
    }
}

private extension View {
    /// Column headers: subdued caption weight.
    func standingsHeader() -> some View {
        font(SessionsTypography.caption.weight(.semibold))
            .foregroundStyle(Color.sessionsSubduedText)
            .lineLimit(1)
    }
}

/// The last five results, oldest first: a lettered dot per game. Tapping a
/// dot shows its summary, and "Open game" when the viewer's team played it.
struct StandingsFormDots: View {
    let form: [StandingsFormGame]
    /// The team whose form this is, for the match card's first side.
    let team: (name: String, mark: TeamMark)
    let shape: StandingsTableShape
    let size: CGFloat
    /// Each dot's tap target width; the target spans the row's height.
    var slot: CGFloat = 24
    var canOpen: (StandingsFormGame) -> Bool = { _ in false }
    var onOpen: (StandingsFormGame) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(form.suffix(5).enumerated()), id: \.offset) { _, game in
                StandingsFormDot(game: game, team: team, shape: shape, size: size, canOpen: canOpen(game)) {
                    onOpen(game)
                }
                .frame(width: slot)
                .frame(maxHeight: .infinity)
            }
        }
    }

    /// The letter's ink: the result colour mixed toward the text colour, so
    /// it clears 4.5:1 on the tinted dot in light and dark.
    static func ink(_ result: StandingsResult) -> Color {
        tone(result).mix(with: .primary, by: 0.35)
    }

    static func tone(_ result: StandingsResult) -> Color {
        switch result {
        case .win: .sessionsPositiveText
        case .loss: .sessionsCriticalText
        case .draw: .sessionsSubduedText
        }
    }
}

/// A result's lettered dot on its tint: the form strip's, and larger on the
/// match card's header.
struct StandingsResultDot: View {
    let result: StandingsResult
    let size: CGFloat
    var font: Font = SessionsTypography.captionSmall.weight(.bold)

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Text(verbatim: StandingsFormat.formLetter(result))
            .font(font)
            .foregroundStyle(StandingsFormDots.ink(result))
            .frame(width: size, height: size)
            .background(StandingsFormDots.tone(result).opacity(0.16), in: brand.radii.roundShape)
    }
}

/// One form dot: its letter on its result's tone, the match card on tap.
struct StandingsFormDot: View {
    let game: StandingsFormGame
    let team: (name: String, mark: TeamMark)
    let shape: StandingsTableShape
    let size: CGFloat
    let canOpen: Bool
    let onOpen: () -> Void

    @Environment(\.brandTheme) private var brand
    @State private var showsCard = false

    var body: some View {
        Button {
            showsCard = true
        } label: {
            StandingsResultDot(result: game.result, size: size)
                // The whole slot, full row height, takes the tap.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(StandingsFormat.formAccessibilityLabel(game, shape: shape))
        .popover(isPresented: $showsCard) {
            StandingsMatchCardView(
                card: StandingsFormat.matchCard(game, team: team, shape: shape),
                canOpen: canOpen
            ) {
                showsCard = false
                onOpen()
            }
            .presentationCompactAdaptation(.popover)
            // An opaque surface, not the system's glass.
            .presentationBackground(brand.surfacePrimaryBackground)
            .brandTheme(brand)
        }
    }
}

/// A recent game at a glance — the form dot's card: the result and date,
/// each side's mark, name, set chips (or score) and total, and "Open game"
/// when the viewer's team played it.
struct StandingsMatchCardView: View {
    let card: StandingsFormat.MatchCard
    let canOpen: Bool
    let onOpen: () -> Void

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .caption) private var pillSize: CGFloat = 24
    @ScaledMetric(relativeTo: .caption) private var chipWidth: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HStack(spacing: SessionsSpacing.sm) {
                    StandingsResultDot(
                        result: card.result,
                        size: pillSize,
                        font: SessionsTypography.caption.weight(.bold)
                    )
                    Text(card.headline)
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    Spacer(minLength: SessionsSpacing.sm)
                    Text(card.date)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    side(card.team)
                    side(card.opponent)
                }
            }
            .padding(SessionsSpacing.md + 2)
            if canOpen {
                Divider()
                Button(action: onOpen) {
                    HStack {
                        Text(L10n.string("league.standings.form.openGame"))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .padding(.horizontal, SessionsSpacing.md + 2)
                    .padding(.vertical, SessionsSpacing.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 260)
        .accessibilityElement(children: .contain)
    }

    private func side(_ side: StandingsFormat.MatchCard.Side) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            TeamBadge(side.mark, size: 24)
            // One line per side: the name shrinks a touch, then truncates,
            // and takes what the chips leave — the chips never squeeze.
            Text(side.name)
                .font(side.won ? SessionsTypography.rowSubtitle.weight(.semibold) : SessionsTypography.rowSubtitle)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if side.forfeited {
                Text(L10n.string("league.standings.match.forfeit"))
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .foregroundStyle(Color.sessionsCriticalText)
                    .padding(.horizontal, SessionsSpacing.xs + 2)
                    .padding(.vertical, 1)
                    .background(Color.sessionsCriticalText.opacity(0.12), in: brand.radii.roundShape)
                    .fixedSize()
            }
            ForEach(Array(side.sets.enumerated()), id: \.offset) { index, points in
                Text(verbatim: StandingsFormat.number(points))
                    .font(SessionsTypography.caption.monospacedDigit().weight(side.wonSets[index] ? .bold : .regular))
                    .foregroundStyle(side.wonSets[index] ? Color.primary : Color.sessionsSubduedText)
                    .frame(minWidth: chipWidth)
                    .padding(.vertical, 2)
                    .background(brand.surfaceSecondaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.sm))
                    .fixedSize()
            }
            if let total = side.total {
                Text(verbatim: StandingsFormat.number(total))
                    .font(SessionsTypography.rowSubtitle.weight(.bold).monospacedDigit())
                    .frame(minWidth: chipWidth, alignment: .trailing)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The one legend under every division's table, as three cards — how
/// points work (a tile per result), breaking ties (a numbered stepper) and
/// the columns (abbreviation chips) — all from the same `standingsTable` the
/// tables draw. Side by side when there is room, stacked on a phone.
struct StandingsLegend: View {
    let shape: StandingsTableShape

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                cards.frame(minWidth: 260, maxWidth: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                cards
            }
        }
    }

    @ViewBuilder
    private var cards: some View {
        if !StandingsFormat.pointsTiles(shape).isEmpty {
            card(L10n.string("league.standings.legend.points")) { StandingsPointsTiles(shape: shape) }
        }
        if !shape.tiebreakers.isEmpty {
            card(L10n.string("league.standings.legend.ties")) { StandingsTiebreakSteps(shape: shape) }
        }
        card(L10n.string("league.standings.legend.columnsCard")) { StandingsColumnChips(shape: shape) }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .accessibilityAddTraits(.isHeader)
                content()
            }
        }
    }
}

/// "How points work": a tile per result — its dot, its label, and what it
/// is worth, large.
struct StandingsPointsTiles: View {
    let shape: StandingsTableShape

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 22

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 96), spacing: SessionsSpacing.sm, alignment: .topLeading)],
            alignment: .leading,
            spacing: SessionsSpacing.sm
        ) {
            ForEach(StandingsFormat.pointsTiles(shape), id: \.result) { tile in
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    dot(tile.result)
                    Text(StandingsFormat.pointsLabel(tile.result))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: StandingsFormat.pointsValue(tile.value))
                        .font(SessionsTypography.numberMedium.monospacedDigit())
                        .foregroundStyle(ink(tile.value))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsSpacing.sm)
                .background(brand.surfaceSecondaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.md))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(StandingsFormat.pointsLine(tile.result, value: tile.value))
            }
        }
    }

    @ViewBuilder
    private func dot(_ result: StandingsFormat.PointsResult) -> some View {
        switch result {
        case .win: StandingsResultDot(result: .win, size: dotSize)
        case .draw: StandingsResultDot(result: .draw, size: dotSize)
        case .loss: StandingsResultDot(result: .loss, size: dotSize)
        case .forfeitWin, .forfeitLoss:
            let tone = result == .forfeitWin ? StandingsResult.win : .loss
            Image(systemName: "flag.fill")
                .font(SessionsTypography.captionSmall.weight(.bold))
                .foregroundStyle(StandingsFormDots.ink(tone))
                .frame(width: dotSize, height: dotSize)
                .background(StandingsFormDots.tone(tone).opacity(0.16), in: brand.radii.roundShape)
        }
    }

    private func ink(_ value: Int) -> Color {
        value > 0 ? .sessionsPositiveText : value < 0 ? .sessionsCriticalText : .sessionsSubduedText
    }
}

/// "Breaking ties": a numbered stepper, each step a title and one help line,
/// then "Still level? Teams share the place."
struct StandingsTiebreakSteps: View {
    let shape: StandingsTableShape

    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .caption) private var stepSize: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shape.tiebreakers.enumerated()), id: \.offset) { index, tiebreaker in
                let step = StandingsFormat.tiebreakStep(tiebreaker, unit: shape.scoreUnit)
                HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(index + 1)")
                            .font(SessionsTypography.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(brand.accentTextColor)
                            .frame(width: stepSize, height: stepSize)
                            .background(brand.accentColor.opacity(0.14), in: brand.radii.roundShape)
                        if index < shape.tiebreakers.count - 1 {
                            Rectangle()
                                .fill(Color.sessionsSeparator)
                                .frame(width: 1)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        Text(step.help)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, SessionsSpacing.md)
                }
                .accessibilityElement(children: .combine)
            }
            Text(StandingsFormat.tiebreakStillLevel)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
        }
    }
}

/// "Columns": each shown column's abbreviation chip and full name, in two
/// columns.
struct StandingsColumnChips: View {
    let shape: StandingsTableShape

    @Environment(\.brandTheme) private var brand

    private var entries: [(abbreviation: String, name: String)] {
        shape.columns.map {
            (StandingsFormat.abbreviation($0, unit: shape.scoreUnit), StandingsFormat.name($0, unit: shape.scoreUnit))
        } + [(StandingsFormat.formAbbreviation, StandingsFormat.formName)]
    }

    var body: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: SessionsSpacing.sm, alignment: .topLeading),
                GridItem(.flexible(), spacing: SessionsSpacing.sm, alignment: .topLeading),
            ],
            alignment: .leading,
            spacing: SessionsSpacing.sm
        ) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
                    Text(entry.abbreviation)
                        .font(SessionsTypography.captionSmall.weight(.semibold).monospaced())
                        .padding(.horizontal, SessionsSpacing.xs + 2)
                        .padding(.vertical, 2)
                        .background(brand.surfaceSecondaryBackground, in: brand.radii.roundShape)
                        .fixedSize()
                    Text(entry.name)
                        .font(SessionsTypography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.name)
            }
        }
    }
}

/// The Standings tab: a section per division (no header for a single
/// unnamed one), then the one legend.
struct LeagueStandingsSections: View {
    let divisions: [LeagueDivision]
    let shape: StandingsTableShape
    let viewerTeamIds: Set<ID>
    var onSelectTeam: ((LeagueDivision.Standing) -> Void)? = nil

    @Environment(\.brandTheme) private var brand
    @State private var showsLegend = false

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            ForEach(divisions) { division in
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    if divisions.count > 1 || division.name.nilIfBlank != nil {
                        SectionHeader(division.name)
                    }
                    StandingsTable(
                        standings: division.standings,
                        shape: shape,
                        highlighted: viewerTeamIds,
                        onSelectTeam: onSelectTeam
                    )
                }
            }
            // The legend lives in a sheet, one tap from under the tables.
            if shape.hasRules {
                Button {
                    showsLegend = true
                } label: {
                    Label(L10n.string("league.standings.howItWorks"), systemImage: "info.circle")
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, SessionsSpacing.sm)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showsLegend) {
            StandingsLegendSheet(shape: shape)
                .presentationDetents([.medium, .large])
                .brandedSheet(brand)
        }
    }
}

/// "How standings work": the legend's three cards in a sheet.
struct StandingsLegendSheet: View {
    let shape: StandingsTableShape

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            ScrollView {
                StandingsLegend(shape: shape)
                    .padding()
            }
            .brandedSheetSurface(brand)
            .navigationTitle(L10n.string("league.standings.howItWorks"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                SessionsCloseToolbarItem()
            }
        }
    }
}

/// The overview's teaser: the viewer's division (else the first), its top
/// five and the viewer's own row below them, W L [T] PTS, then
/// "Full standings".
struct StandingsTeaser: View {
    let division: LeagueDivision
    let shape: StandingsTableShape
    let viewerTeamIds: Set<ID>
    /// Another team's name was tapped; nil leaves other names plain.
    var onSelectTeam: ((LeagueDivision.Standing) -> Void)? = nil
    let onFullStandings: () -> Void

    @Environment(\.brandTheme) private var brand
    @State private var openingTeam: StandingsTable.OpenedGame?
    private let metrics = StandingsMetrics()

    init(
        division: LeagueDivision,
        shape: StandingsTableShape,
        viewerTeamIds: Set<ID>,
        onSelectTeam: ((LeagueDivision.Standing) -> Void)? = nil,
        onFullStandings: @escaping () -> Void
    ) {
        self.division = division
        self.shape = shape
        self.viewerTeamIds = viewerTeamIds
        self.onSelectTeam = onSelectTeam
        self.onFullStandings = onFullStandings
    }

    var body: some View {
        let columns = StandingsFormat.teaserColumns(shape)
        let items = StandingsFormat.teaserItems(division.standings, viewerTeamIds: viewerTeamIds)
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(L10n.string("league.tab.standings"), subtitle: division.name.nilIfBlank)
            SessionsCard(padding: 0) {
                VStack(spacing: 0) {
                    row(
                        standing: nil,
                        team: L10n.string("league.standings.team"),
                        values: columns.map { StandingsFormat.abbreviation($0, unit: shape.scoreUnit) },
                        header: true
                    )
                    .frame(height: metrics.headerHeight)
                    if items.isEmpty {
                        Divider()
                        Text(L10n.string("league.standings.empty"))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    ForEach(items) { item in
                        Divider()
                        switch item {
                        case .gap:
                            // Rows skipped between the top five and the viewer's.
                            Text(verbatim: "…")
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, SessionsSpacing.xs)
                                .accessibilityHidden(true)
                        case .row(let standing):
                            let isViewers = viewerTeamIds.contains(standing.teamId)
                            row(
                                standing: standing,
                                team: standing.teamName,
                                values: columns.map { StandingsFormat.cell($0, standing) },
                                header: false,
                                isViewers: isViewers
                            )
                            .padding(.vertical, SessionsSpacing.sm)
                            .frame(minHeight: metrics.rowHeight)
                            .modifier(rowAccessibility(standing, columns: columns))
                            // The viewer's band is its own plain rectangle behind
                            // the row, with the 3pt accent bar on its leading edge.
                            .background {
                                if isViewers {
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(brand.accentColor.opacity(0.1))
                                        Rectangle().fill(brand.accentColor).frame(width: 3)
                                    }
                                    .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                    // The way into the whole table, as the card's own footer.
                    Divider()
                    Button(action: onFullStandings) {
                        HStack(spacing: SessionsSpacing.xs) {
                            Text(L10n.string("league.standings.full"))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(SessionsTypography.rowSubtitle.weight(.semibold))
                        .foregroundStyle(brand.accentTextColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, SessionsSpacing.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationDestination(item: $openingTeam) { team in
            TeamView(teamId: team.id, name: team.title)
        }
    }

    private func rowAccessibility(_ standing: LeagueDivision.Standing, columns: [StandingsColumn]) -> StandingsRowAccessibility {
        let isViewers = viewerTeamIds.contains(standing.teamId)
        let activate: (() -> Void)? = if isViewers {
            { openingTeam = StandingsTable.OpenedGame(id: standing.teamId, title: standing.teamName) }
        } else if let onSelectTeam {
            { onSelectTeam(standing) }
        } else {
            nil
        }
        return StandingsRowAccessibility(
            label: StandingsFormat.rowAccessibilityLabel(
                standing, columns: columns, unit: shape.scoreUnit, isViewers: isViewers
            ),
            activate: activate,
            dots: []
        )
    }

    /// Names as in the full table: another team's is an accent link, the
    /// viewer's own is semibold primary and opens its team page.
    @ViewBuilder
    private func name(_ standing: LeagueDivision.Standing, isViewers: Bool) -> some View {
        let label = Text(standing.teamName)
            .fontWeight(isViewers ? .semibold : nil)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        if isViewers {
            VerticalsLink(.team(id: standing.teamId, name: standing.teamName)) {
                label.foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
        } else if let onSelectTeam {
            Button { onSelectTeam(standing) } label: {
                label.foregroundStyle(brand.accentTextColor)
            }
            .buttonStyle(.plain)
        } else {
            label.foregroundStyle(.primary)
        }
    }

    /// The header row when `standing` is nil: "#" above the marks.
    private func row(
        standing: LeagueDivision.Standing?,
        team: String,
        values: [String],
        header: Bool,
        isViewers: Bool = false
    ) -> some View {
        HStack(spacing: 0) {
            Group {
                if let standing {
                    StandingsTeamMark(mark: standing.mark, rank: standing.rank, isViewers: isViewers)
                } else {
                    Text(StandingsFormat.rankAbbreviation)
                        .accessibilityLabel(StandingsFormat.rankName)
                }
            }
            .frame(width: metrics.markSize)
            .padding(.trailing, SessionsSpacing.sm)
            VStack(alignment: .leading, spacing: 2) {
                if let standing {
                    name(standing, isViewers: isViewers)
                } else {
                    Text(team)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                Text(verbatim: value)
                    .fontWeight(!header && index == values.count - 1 ? .semibold : nil)
                    .frame(width: metrics.statWidth, alignment: .trailing)
            }
        }
        .font(header ? SessionsTypography.caption.weight(.semibold) : SessionsTypography.rowSubtitle.monospacedDigit())
        .foregroundStyle(header ? Color.sessionsSubduedText : .primary)
        .padding(.horizontal, SessionsSpacing.md)
    }
}

/// A standings table while it loads: the same pinned column, row heights and
/// stat widths, with placeholders in the value positions.
struct StandingsTableSkeleton: View {
    var rows = 6
    var columns = 6

    private let metrics = StandingsMetrics()

    var body: some View {
        SessionsCard(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: SessionsSpacing.sm) {
                    SkeletonText(characters: 1, font: SessionsTypography.caption.weight(.semibold))
                        .frame(width: metrics.markSize)
                    SkeletonText(characters: 4, font: SessionsTypography.caption.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, SessionsSpacing.md)
                .frame(height: metrics.headerHeight)
                ForEach(0..<rows, id: \.self) { _ in
                    Divider()
                    HStack(spacing: SessionsSpacing.sm) {
                        SkeletonView(cornerRadius: \.round)
                            .frame(width: metrics.markSize, height: metrics.markSize)
                        SkeletonText(characters: 14, font: SessionsTypography.rowSubtitle)
                        Spacer(minLength: 0)
                        ForEach(0..<columns, id: \.self) { _ in
                            SkeletonText(characters: 2, font: SessionsTypography.rowSubtitle)
                                .frame(width: metrics.statWidth, alignment: .trailing)
                        }
                    }
                    .padding(.horizontal, SessionsSpacing.md)
                    .frame(height: metrics.rowHeight)
                }
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Previews

#if DEBUG
enum StandingsPreviewData {
    static let volleyball = StandingsTableShape(
        points: StandingsPoints(win: 2, draw: 1, loss: 0, forfeitWin: 2, forfeitLoss: -1),
        tiebreakers: [.headToHead, .setDifference, .setsWon],
        columns: [.wins, .losses, .draws, .forfeitWins, .forfeitLosses, .points, .setsWon, .setsLost, .setDifference],
        scoreUnit: .points
    )

    static func division(_ name: String, _ teams: [String]) -> LeagueDivision {
        let forms: [[StandingsResult]] = [
            [.win, .win, .loss, .win, .win], [.loss, .win, .draw, .win, .loss], [.loss, .loss, .win, .draw, .loss],
        ]
        let palette = ["#1f4e8c", "#c0392b", "#2e7d32", "#f2a900", "#6a1b9a", "#00838f"]
        var rank = 1
        var standings: [LeagueDivision.Standing] = []
        for (index, team) in teams.enumerated() {
            let wins = max(0, teams.count - index - 1)
            let losses = index
            let draws = index % 4 == 3 ? 1 : 0
            let points = wins * 2 + draws
            // A full tie shares a place: the 6th and 7th read "6, 6".
            if index > 0, index != 6 { rank = index + 1 }
            standings.append(LeagueDivision.Standing(
                teamId: ID("\(name)-\(index)"),
                teamName: team,
                mark: TeamMark(
                    name: team,
                    abbreviation: String(team.split(separator: " ").compactMap(\.first).prefix(3)),
                    colors: index % 4 == 3 ? [] : [palette[index % palette.count]]
                ),
                rank: index == 6 ? 6 : rank,
                wins: wins,
                losses: losses,
                draws: draws,
                played: wins + losses + draws,
                forfeitWins: index == 2 ? 1 : 0,
                forfeitLosses: index == teams.count - 1 ? 1 : 0,
                points: points,
                setsWon: wins * 2 + 1,
                setsLost: losses * 2 + 1,
                form: forms[index % forms.count].enumerated().map { week, result in
                    let opponent = teams[(index + week + 1) % teams.count]
                    return StandingsFormGame(
                        result: result,
                        sessionId: ID("\(name)-\(index)-\(week)"),
                        opponentId: ID("\(name)-\((index + week + 1) % teams.count)"),
                        opponentName: opponent,
                        setsFor: result == .win ? 2 : 1,
                        setsAgainst: result == .loss ? 2 : 1,
                        forfeit: week == 2 && index == teams.count - 1,
                        playedAt: Date(timeIntervalSince1970: 1_791_000_000 + Double(week) * 604_800),
                        sets: week == 2 && index == teams.count - 1 ? [] : (
                            result == .win
                                ? [.init(ours: 25, theirs: 21), .init(ours: 19, theirs: 25), .init(ours: 15, theirs: 11)]
                                : result == .loss
                                    ? [.init(ours: 22, theirs: 25), .init(ours: 25, theirs: 23), .init(ours: 9, theirs: 15)]
                                    : [.init(ours: 25, theirs: 20), .init(ours: 18, theirs: 25)]
                        ),
                        opponentMark: TeamMark(
                            name: opponent,
                            abbreviation: String(opponent.split(separator: " ").compactMap(\.first).prefix(3)),
                            colors: [palette[(index + week + 1) % palette.count]]
                        )
                    )
                }
            ))
        }
        return LeagueDivision(id: ID(name), name: name, teamIds: Set(standings.map(\.teamId)), standings: standings)
    }

    static let divisions = [
        division("Advanced", ["Block Party", "Dig Deep", "Net Gains", "Set to Kill", "Ace Ventura", "Bump Set Spike", "Serve-ivors"]),
        division("Intermediate", [
            "Sets on the Beach", "Kiss My Ace", "Hit Happens", "Pass Me a Beer", "Spike Lee",
            "Notorious D.I.G.", "Volley Llamas", "Net Results", "Blockheads", "Unbe-leaf-able",
            "Dig It", "Side Out",
        ]),
    ]
}

#Preview("Standings") {
    NavigationStack {
        ScrollView {
            LeagueStandingsSections(
                divisions: StandingsPreviewData.divisions,
                shape: StandingsPreviewData.volleyball,
                viewerTeamIds: [ID("Intermediate-8")],
                onSelectTeam: { _ in }
            )
            .padding()
        }
    }
}

#Preview("Teaser") {
    ScrollView {
        StandingsTeaser(
            division: StandingsPreviewData.divisions[1],
            shape: StandingsPreviewData.volleyball,
            viewerTeamIds: [ID("Intermediate-8")],
            onFullStandings: {}
        )
        .padding()
        StandingsTableSkeleton().padding()
    }
}
#endif
