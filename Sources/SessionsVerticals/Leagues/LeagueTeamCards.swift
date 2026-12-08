import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A team's row in its division's table, with what its record card says
/// beside the heading.
struct LeagueTeamRecord: Sendable, Hashable {
    let standing: LeagueDivision.Standing
    /// How many teams the division ranks.
    let teamCount: Int
    /// The division's name, when the league has more than one to tell apart.
    let divisionName: String?

    /// The first of `teamIds` with a row in `divisions`' tables.
    static func find(teamIds: [ID], in divisions: [LeagueDivision]) -> LeagueTeamRecord? {
        for teamId in teamIds {
            for division in divisions {
                if let standing = division.standings.first(where: { $0.teamId == teamId }) {
                    return LeagueTeamRecord(
                        standing: standing,
                        teamCount: division.standings.count,
                        divisionName: divisions.count > 1 ? division.name.nilIfBlank : nil
                    )
                }
            }
        }
        return nil
    }

    /// The same record, told apart from the team's others by `name` — its
    /// league, on a team's page that plays in several.
    func named(_ name: String?) -> LeagueTeamRecord {
        LeagueTeamRecord(standing: standing, teamCount: teamCount, divisionName: name?.nilIfBlank)
    }

    /// "4 of 5 · Advanced": the team's place, and its division when the
    /// league has several.
    var secondary: String {
        let place = L10n.format("leagues.record.place %lld %lld", table: .leagues, standing.rank, teamCount)
        return [place, divisionName].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The viewer's team at a glance, as one compact stat row — its place (and
/// division), its record W–L[–T] and its points — then its last five as the
/// table's form strip, each dot opening the same match card. The web's
/// `LeagueTeamRecordCard`.
struct LeagueTeamRecordCard: View {
    /// The team's name on the Overview; "Record" on the team's own page.
    let heading: String
    let record: LeagueTeamRecord
    let shape: StandingsTableShape
    /// The team the heading's link opens, if any.
    var team: (id: ID, name: String)?
    /// The viewer plays on this team: its games open from the strip.
    var isViewers = true

    @ScaledMetric(relativeTo: .caption) private var dotSize: CGFloat = 22
    @State private var openingGame: StandingsTable.OpenedGame?

    /// "5–4" or "5–4–1" when the league keeps ties.
    static func recordLine(_ standing: LeagueDivision.Standing, shape: StandingsTableShape) -> String {
        var parts = [standing.wins, standing.losses]
        if shape.columns.contains(.draws) || standing.draws > 0 { parts.append(standing.draws) }
        return parts.map(StandingsFormat.number).joined(separator: "\u{2013}")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(heading, subtitle: record.divisionName) {
                if let team {
                    VerticalsLink(.team(id: team.id, name: team.name)) {
                        Text(L10n.string("leagues.fixture.teamMenu.viewTeam", table: .leagues))
                            .font(SessionsTypography.caption.weight(.semibold))
                    }
                }
            }
            SessionsCard {
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                        stat(
                            StandingsFormat.number(record.standing.rank),
                            label: L10n.string("league.team.stat.place"),
                            detail: L10n.format("league.team.stat.of %lld", record.teamCount)
                        )
                        stat(
                            Self.recordLine(record.standing, shape: shape),
                            label: L10n.string("league.team.stat.record"),
                            detail: nil
                        )
                        stat(
                            StandingsFormat.number(record.standing.points),
                            label: L10n.string("league.team.stat.points"),
                            detail: nil
                        )
                    }
                    let form = Array(record.standing.form.suffix(5))
                    if !form.isEmpty {
                        Divider()
                        HStack(spacing: SessionsSpacing.sm) {
                            Text(L10n.string("league.team.stat.form"))
                                .font(SessionsTypography.caption.weight(.semibold))
                                .foregroundStyle(Color.sessionsSubduedText)
                            Spacer(minLength: 0)
                            StandingsFormDots(
                                form: form,
                                team: (record.standing.teamName, record.standing.mark),
                                shape: shape,
                                size: dotSize,
                                slot: max(28, dotSize + 6),
                                canOpen: { isViewers && $0.sessionId != nil },
                                onOpen: { game in
                                    guard let sessionId = game.sessionId else { return }
                                    openingGame = StandingsTable.OpenedGame(
                                        id: sessionId,
                                        title: String(
                                            format: L10n.string("league.fixture.versus %@ %@"),
                                            record.standing.teamName, game.opponentName ?? ""
                                        )
                                    )
                                }
                            )
                            .fixedSize()
                        }
                        // Each dot stays its own button, so VoiceOver can open
                        // any one game's card.
                        .accessibilityElement(children: .contain)
                    }
                }
            }
        }
        .navigationDestination(item: $openingGame) { game in
            FixtureView(fixtureId: game.id, title: game.title)
        }
    }

    private func stat(_ value: String, label: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            Text(verbatim: value)
                .font(SessionsTypography.numberMedium.monospacedDigit())
            if let detail {
                Text(detail)
                    .font(SessionsTypography.captionSmall)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The Overview's roster card: the team's players, captains first, each
/// captain tagged, and the rest of the team one tap away on its page.
struct LeagueRosterCard: View {
    let team: TeamDetail

    /// How many teammates the card lists before linking out, as the web.
    static let limit = 8

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(L10n.string("team.roster"), subtitle: team.name) {
                // A captain updates the roster from the team's own page.
                if team.isCaptain {
                    VerticalsLink(.team(id: team.id, name: team.name)) {
                        Text(L10n.string("league.team.update"))
                            .font(SessionsTypography.caption.weight(.semibold))
                    }
                }
            }
            SessionsCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(team.members.prefix(Self.limit).enumerated()), id: \.element.id) { index, member in
                        if index > 0 { Divider().padding(.leading, 52) }
                        HStack(spacing: SessionsSpacing.md) {
                            Avatar(name: member.name, url: member.photoURL, thumbHash: member.thumbHash, size: 28)
                            Text(member.name)
                                .font(SessionsTypography.rowTitle)
                                .lineLimit(1)
                            Spacer(minLength: SessionsSpacing.sm)
                            if member.role == "captain" {
                                Pill(L10n.string("team.role.captain"))
                            }
                        }
                        .padding(.horizontal, SessionsSpacing.md)
                        .padding(.vertical, SessionsSpacing.sm)
                    }
                    if team.members.count > Self.limit {
                        Divider()
                        VerticalsLink(.team(id: team.id, name: team.name)) {
                            Text(L10n.string("leagues.roster.seeAll", table: .leagues))
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(SessionsSpacing.md)
                        }
                    }
                }
            }
        }
    }
}

/// The season at a glance: its dates, and how many games the viewer's team
/// has played.
struct LeagueSeasonCard: View {
    let dates: String?
    let played: Int?

    var body: some View {
        if dates != nil || played != nil {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                SectionHeader(L10n.string("leagues.season.heading", table: .leagues))
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        if let dates {
                            row(L10n.string("leagues.season.dates", table: .leagues), dates)
                        }
                        if let played {
                            row(L10n.string("leagues.season.played", table: .leagues), "\(played)")
                        }
                    }
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Text(label)
                .foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(SessionsTypography.rowSubtitle)
        .accessibilityElement(children: .combine)
    }
}
