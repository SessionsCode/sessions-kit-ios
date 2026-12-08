import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A league fixture's session page leads with the match itself — the web's
/// fixture cover on `/account/schedule/<booking>`: the fixture's own match
/// card (``FixtureMatchCard``, its `.cover` surface) printed on a paint split
/// on a slant between the two teams' colours, its status under it, and the
/// way into the fixture's page ("Match details"). It reads the fixture the
/// way that page does (``FixtureModel``), which the session page owns and
/// loads — a view that draws nothing until its data arrives can't start the
/// load itself. Draws nothing until the fixture loads, or for a fixture with
/// no two sides yet.
public struct SessionFixtureCover: View {
    let model: FixtureModel

    public init(model: FixtureModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            if let detail = model.detail, detail.fixture.homeMark != nil, detail.fixture.awayMark != nil {
                let fixture = detail.fixture
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    cover(fixture, league: detail.leagueName)
                    NavigationLink(value: VerticalsRoute.fixture(id: fixture.id, title: fixture.title)) {
                        Label(L10n.string("league.fixture.matchDetails"), systemImage: "chart.bar")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
                .transition(.opacity)
            }
        }
    }

    /// The shared native cover (``SessionCover``): the teams' split paint,
    /// the matchup as its figure with the status under it, and the league
    /// as the kicker — the nav bar already names the session.
    private func cover(_ fixture: LeagueFixture, league: String?) -> some View {
        SessionCover(kicker: league) {
            Self.paint(home: fixture.homeMark, away: fixture.awayMark)
        } figure: {
            VStack(spacing: SessionsSpacing.md) {
                FixtureMatchCard(fixture: fixture, surface: .cover)
                if let status = Self.status(fixture) {
                    SessionCoverChip(status).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// The two teams' colours, home leading and away trailing, blending
    /// through the middle on a slant — the team-v-team gradient the web's
    /// cover, card and summary share. A team with no colours paints a
    /// neutral slate. The cover's own scrim goes over it.
    static func paint(home: TeamMark?, away: TeamMark?) -> some View {
        let neutral = Color(white: 0.32)
        return TeamVersusGradient(
            home: home?.accent ?? neutral,
            away: away?.accent ?? neutral
        )
    }

    /// "Final", "In progress", "Up next" — the web cover's status. Nil for a
    /// forfeit, a postponement or a cancellation, which the card's centre
    /// already says.
    static func status(_ fixture: LeagueFixture, now: Date = .now) -> String? {
        switch fixture.outcome {
        case .final:
            return L10n.string("league.fixture.final")
        case .scheduled:
            guard let start = fixture.startAt else { return nil }
            if now < start { return L10n.string("league.fixture.upNext") }
            if let end = fixture.endAt, now > end { return nil }
            return L10n.string("league.fixture.inProgress")
        case .forfeit, .postponed, .cancelled:
            return nil
        }
    }
}
