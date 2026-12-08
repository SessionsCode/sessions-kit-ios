import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// What sits between the two sides of a fixture's match card, on a
/// fixture's own page. Only the
/// centre changes between an upcoming and a played fixture.
enum FixtureCardCenter: Equatable {
    /// A played match with numbers: "2 – 1", the winner's at full weight.
    case score(home: Int, away: Int, winner: ScoreSheet.Side?)
    /// A forfeit's marks in the score's place: "W – FF", or "FF – FF".
    case forfeit(home: LeagueFixture.ForfeitMark, away: LeagueFixture.ForfeitMark)
    /// A winner recorded with no score: a quiet dash, and the caption says
    /// who won.
    case decided(winner: ScoreSheet.Side?)
    case postponed
    case cancelled
    /// Still to come: the day and the time, small.
    case upcoming(Date)
    /// Still to come with no start time: a quiet dash.
    case unscheduled

    init(_ fixture: LeagueFixture) {
        switch fixture.outcome {
        case .forfeit:
            self = .forfeit(
                home: fixture.forfeitMark(for: .home) ?? .forfeited,
                away: fixture.forfeitMark(for: .away) ?? .forfeited
            )
        case .postponed:
            self = .postponed
        case .cancelled:
            self = .cancelled
        case .final(let home?, let away?, let winner, _):
            self = .score(home: home, away: away, winner: winner)
        case .final(_, _, let winner, _):
            self = .decided(winner: winner)
        case .scheduled:
            self = fixture.startAt.map(Self.upcoming) ?? .unscheduled
        }
    }

    /// The card says when the fixture starts, so the page's when-and-where
    /// card leaves the date out.
    var showsStart: Bool {
        if case .upcoming = self { return true }
        return false
    }
}

/// A fixture's own page leads with this card — after ScoreKeep's finished
/// match hero (`MatchSummaryHero`, `SummaryScoreHeadline`,
/// `MatchSummaryTint`): home on the left and away on the right, each its
/// large badge with its name centred under it; between them the score, a
/// forfeit's marks, the state's tag, or the start time; the set chips
/// beneath; and, once there is a winner, the card washed in the winner's
/// colour, stronger at the top. Each side the viewer may see the lineup of
/// opens its menu from its badge and name, with a small "…" button on the
/// badge's corner as the visible hint.
struct FixtureMatchCard: View {
    /// Where the matchup is drawn: boxed on the page's surface, or bare on a
    /// session page's cover (``SessionFixtureCover``), whose team paint and
    /// light ink stand behind it — the web's `FixtureMatchCard surface`.
    enum Surface: Sendable {
        case card
        case cover
    }

    let fixture: LeagueFixture
    var menus: [ScoreSheet.Side: FixtureTeamMenu] = [:]
    var surface: Surface = .card

    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = TeamBadge.heroSize
    /// The "…" button on a side's badge, an avatar's edit badge in size.
    @ScaledMetric(relativeTo: .body) private var hintSize: CGFloat = 26

    private var center: FixtureCardCenter { FixtureCardCenter(fixture) }

    var body: some View {
        VStack(spacing: SessionsSpacing.md) {
            HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                side(.home)
                centerView
                    .frame(minHeight: badgeSize)
                    .fixedSize(horizontal: true, vertical: false)
                    // The matchup's one heading element, read first; each
                    // side's menu is its own element beside it.
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(fixture.accessibilitySummary)
                    .accessibilitySortPriority(1)
                side(.away)
            }
            Group {
                if !fixture.setScores.isEmpty {
                    FixtureSetChips(sets: fixture.setScores, home: fixture.homeMark, away: fixture.awayMark, onCover: surface == .cover)
                        .frame(maxWidth: .infinity)
                }
                if let caption {
                    Text(caption)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                if case .final(_, _, _, true) = fixture.outcome {
                    StatusBadge(L10n.string("league.fixture.pendingReview"), tone: .warning)
                        .fixedSize()
                }
            }
            // The heading's label already says the result.
            .accessibilityHidden(true)
        }
        .padding(.horizontal, surface == .card ? SessionsSpacing.md : 0)
        .padding(.top, surface == .card ? SessionsSpacing.lg : 0)
        .padding(.bottom, surface == .card ? SessionsSpacing.md : 0)
        .frame(maxWidth: .infinity)
        .modifier(CardSurface(surface: surface, tint: tint, brand: brand))
        .accessibilityElement(children: .contain)
    }

    /// The card's box and winner wash — left off on a cover, whose own paint
    /// is behind the matchup.
    private struct CardSurface<Tint: View>: ViewModifier {
        let surface: Surface
        let tint: Tint
        let brand: BrandTheme

        func body(content: Content) -> some View {
            switch surface {
            case .card:
                content
                    .background { tint }
                    .background(brand.surfacePrimaryBackground)
                    .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
            case .cover:
                content
            }
        }
    }

    // MARK: Sides

    private func mark(_ side: ScoreSheet.Side) -> TeamMark? {
        side == .home ? fixture.homeMark : fixture.awayMark
    }

    private func name(_ side: ScoreSheet.Side) -> String {
        (side == .home ? fixture.homeName : fixture.awayName)
            ?? L10n.string(side == .home ? "league.fixture.home" : "league.fixture.away")
    }

    /// The side the card leads with: the winner, or with none decided both
    /// read evenly.
    private func leads(_ side: ScoreSheet.Side) -> Bool {
        fixture.winningSide == nil || fixture.winningSide == side
    }

    /// A side with a menu is the menu's target as a whole — its badge and its
    /// name — with the "…" on the badge as the visible hint. One element,
    /// named "<Team>: lineup and actions". A side without one is drawn
    /// plain, and the heading's label speaks for it.
    @ViewBuilder
    private func side(_ side: ScoreSheet.Side) -> some View {
        if let menu = menus[side] {
            Menu {
                menu.items
            } label: {
                sideContent(side, hint: true)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(L10n.format("leagues.fixture.teamMenu.label %@", table: .leagues, name(side)))
        } else {
            sideContent(side, hint: false)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }

    private func sideContent(_ side: ScoreSheet.Side, hint: Bool) -> some View {
        let name = name(side)
        return VStack(spacing: SessionsSpacing.sm) {
            TeamBadge(
                mark(side) ?? TeamMark(name: name, abbreviation: nil),
                size: TeamBadge.heroSize,
                font: SessionsTypography.rowTitleStrong.weight(.heavy)
            )
            // On a cover the badge sits on its own team's colour: a white
            // ring keeps it from melting into that half, as on the web.
            .overlay {
                if surface == .cover {
                    Circle().strokeBorder(.white.opacity(0.9), lineWidth: 3)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if hint { menuHint }
            }
            Text(name)
                .font(leads(side) ? SessionsTypography.rowTitleStrong : SessionsTypography.rowTitle)
                .foregroundStyle(leads(side) ? Color.primary : Color.sessionsSubduedText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    /// The small round "…" on a badge's bottom-trailing corner, like an
    /// avatar's edit badge: the card's surface, a hairline in the separator
    /// colour, a soft shadow, the glyph in the primary text colour. It only
    /// draws; the whole side is the button.
    private var menuHint: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.round, style: .continuous)
        return Image(systemName: "ellipsis")
            .font(SessionsTypography.captionSmall.weight(.bold))
            .foregroundStyle(brand.surfacePrimaryText)
            .frame(width: hintSize, height: hintSize)
            .background(brand.surfacePrimaryBackground, in: shape)
            .overlay(shape.strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1 / displayScale))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.14), radius: 3, y: 1)
            // Hang it off the badge's rim, as an edit badge does.
            .offset(x: hintSize * 0.2, y: hintSize * 0.1)
            .accessibilityHidden(true)
    }

    // MARK: Centre

    @ViewBuilder
    private var centerView: some View {
        switch center {
        case .score(let home, let away, let winner):
            headline(Text("\(home)"), Text("\(away)"), winner: winner)
        case .forfeit(let home, let away):
            headline(
                Text(FixtureRow.forfeitMarkText(home)),
                Text(FixtureRow.forfeitMarkText(away)),
                winner: fixture.winningSide
            )
        case .decided, .unscheduled:
            Text("–")
                .font(SessionsTypography.numberLarge)
                .foregroundStyle(Color.sessionsSubduedText)
        case .postponed:
            StatusBadge(L10n.string("league.fixture.postponed"), tone: .warning)
                .fixedSize()
        case .cancelled:
            StatusBadge(L10n.string("league.fixture.cancelled"), tone: .critical)
                .fixedSize()
        case .upcoming(let start):
            VStack(spacing: 2) {
                Text(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                Text(start.formatted(date: .omitted, time: .shortened))
                    .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                    .foregroundStyle(Color.primary)
            }
            .multilineTextAlignment(.center)
        }
    }

    /// Home's number, a dash, away's: the winner's at full weight, the
    /// other's subdued; with no winner both read evenly.
    private func headline(_ home: Text, _ away: Text, winner: ScoreSheet.Side?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            number(home, leads: winner == nil || winner == .home)
            Text("–")
                .font(SessionsTypography.numberLarge.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
            number(away, leads: winner == nil || winner == .away)
        }
        .lineLimit(1)
    }

    private func number(_ text: Text, leads: Bool) -> some View {
        text
            .font(SessionsTypography.numberLarge.weight(leads ? .heavy : .medium).monospacedDigit())
            .foregroundStyle(leads ? Color.primary : Color.sessionsSubduedText)
    }

    // MARK: Caption and tint

    /// One line under the matchup, only where the centre can't say it: who
    /// a forfeit went to, and who won a match recorded with no score.
    private var caption: String? {
        switch (fixture.outcome, center) {
        case (.forfeit(let winner), _):
            return winner.map { String(format: L10n.string("league.fixture.forfeitWin %@"), $0) }
                ?? L10n.string("league.fixture.forfeit")
        case (_, .decided(let winner?)):
            return L10n.format("leagues.fixture.a11y.won %@", table: .leagues, name(winner))
        default:
            return nil
        }
    }

    /// The whole card sits within both sides' colours — home leading,
    /// blending through the middle, the team-v-team gradient the cover and
    /// the web's card share — stronger at the top and fading to a light
    /// tint at the foot, never to the plain surface. A side with no colours
    /// leaves its half plain.
    @ViewBuilder
    private var tint: some View {
        let (top, bottom) = colorScheme == .dark ? (0.42, 0.18) : (0.24, 0.08)
        TeamVersusGradient(
            home: mark(.home)?.accent ?? .clear,
            away: mark(.away)?.accent ?? .clear
        )
        .mask(LinearGradient(
            colors: [.black.opacity(top), .black.opacity(bottom)],
            startPoint: .top,
            endPoint: .bottom
        ))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// ``FixtureMatchCard``'s own layout — two large badges with their names,
/// the centre's slot between — with placeholders in the value positions.
struct FixtureMatchCardSkeleton: View {
    @Environment(\.brandTheme) private var brand
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = TeamBadge.heroSize

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.sm) {
            side(14)
            SkeletonText(characters: 5, font: SessionsTypography.numberLarge)
                .frame(minHeight: badgeSize)
            side(11)
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.top, SessionsSpacing.lg)
        .padding(.bottom, SessionsSpacing.md)
        .frame(maxWidth: .infinity)
        .background(brand.surfacePrimaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        .accessibilityHidden(true)
    }

    private func side(_ characters: Int) -> some View {
        VStack(spacing: SessionsSpacing.sm) {
            SkeletonView(cornerRadius: \.full).frame(width: badgeSize, height: badgeSize)
            SkeletonText(characters: characters, font: SessionsTypography.rowTitle)
        }
        .frame(maxWidth: .infinity)
    }
}
