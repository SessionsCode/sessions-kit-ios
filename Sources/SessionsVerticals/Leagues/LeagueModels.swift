import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Shared projections

public enum LeagueRegistrationState: Sendable, Hashable {
    case open
    case full
    case closed
}

/// A division's sign-up state for each kind of entry. Mirrors the web's
/// `PublicLeagueSheetModel`: a division takes teams when teams are allowed, its
/// registration is open and it isn't full — and free agents on the same terms
/// against its individual capacity.
struct DivisionAvailability: Sendable, Hashable {
    let acceptsTeams: Bool
    let acceptsIndividuals: Bool
    let isOpen: Bool
    let isFull: Bool

    init(registration: DivisionRegistrationData, isFull: Bool, isFullIndividuals: Bool) {
        isOpen = registration.status == "open"
        acceptsTeams = isOpen && registration.restrictions.teams.allowed && !isFull
        acceptsIndividuals = isOpen && registration.restrictions.individuals.allowed && !isFullIndividuals
        self.isFull = isOpen
            && (!registration.restrictions.teams.allowed || isFull)
            && (!registration.restrictions.individuals.allowed || isFullIndividuals)
    }

    var acceptsEntries: Bool { acceptsTeams || acceptsIndividuals }

    /// Closed to entries: a division drawn for its standings alone.
    static let closed = DivisionAvailability(acceptsTeams: false, acceptsIndividuals: false, isOpen: false, isFull: false)

    /// The league's sign-up deadline, by the rule checkout enforces:
    /// the close when one is set, otherwise the season start. Once it has
    /// passed every division reads closed, whatever its own switch says, as on
    /// the web's league sheet.
    static func deadlinePassed(closesAt: Date?, startsOn: Date?, now: Date = .now) -> Bool {
        guard let deadline = closesAt ?? startsOn else { return false }
        return deadline < now
    }

    private init(acceptsTeams: Bool, acceptsIndividuals: Bool, isOpen: Bool, isFull: Bool) {
        self.acceptsTeams = acceptsTeams
        self.acceptsIndividuals = acceptsIndividuals
        self.isOpen = isOpen
        self.isFull = isFull
    }
}

extension Array where Element == DivisionAvailability {
    var registrationState: LeagueRegistrationState {
        if contains(where: \.acceptsEntries) { return .open }
        if contains(where: \.isFull) { return .full }
        return .closed
    }
}

enum LeagueFormat {
    /// `2026-09-01` (or a full timestamp, which is what `startDate` actually
    /// returns) → that calendar day. Read as a date, not an instant, so a
    /// season starting on the 1st doesn't render as the 31st west of UTC.
    static func day(_ value: String?) -> Date? {
        guard let value, value.count >= 10 else { return nil }
        let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// `Sep 1 – Nov 30, 2026`.
    static func season(start: String?, end: String?) -> String? {
        let startDate = day(start)
        let endDate = day(end)
        switch (startDate, endDate) {
        case let (start?, end?):
            return (start..<max(end, start.addingTimeInterval(1)))
                .formatted(.interval.month(.abbreviated).day().year())
        case let (start?, nil):
            return String(format: L10n.string("league.season.starts %@"), start.formatted(SessionsDateFormat.style().month(.abbreviated).day().year()))
        default:
            return nil
        }
    }

    /// "Sep 17 – Dec 3 · Thursdays": the dates without the year, then the
    /// weekday the season starts on, which a weekly league plays on.
    static func seasonLine(start: Date?, end: Date?, locale: Locale = SessionsDateFormat.locale) -> String? {
        guard let start else { return nil }
        var style = SessionsDateFormat.style().month(.abbreviated).day()
        style.locale = locale
        let dates = end.map { end in
            end > start ? "\(start.formatted(style)) \u{2013} \(end.formatted(style))" : start.formatted(style)
        } ?? start.formatted(style)
        let weekday = Calendar.current.component(.weekday, from: start)
        return "\(dates) · \(L10n.string(forKey: "league.season.weekday.\(weekday)"))"
    }

    /// `volleyball` / `sport.beachVolleyball` → `Beach Volleyball`.
    static func sport(_ type: String?) -> String? {
        guard let raw = type?.split(separator: ".").last, !raw.isEmpty else { return nil }
        var words = ""
        for character in raw {
            if character.isUppercase, !words.isEmpty { words.append(" ") }
            words.append(character)
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The price in force today: the first early tier that hasn't lapsed, or
    /// the base price.
    static func currentPrice(base: Int?, tiers: [PriceTierData], now: Date = Date()) -> Int? {
        let live = tiers
            .filter { ($0.until?.date ?? .distantFuture) > now }
            .sorted { ($0.until?.date ?? .distantFuture) < ($1.until?.date ?? .distantFuture) }
        return live.first?.priceCents ?? base
    }
}

// MARK: - Leagues section

public struct LeagueSummary: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let sport: String?
    public let season: String?
    public let locationName: String?
    public let imageURL: URL?
    public let thumbHash: String?
    public let state: LeagueRegistrationState
    /// The lowest sign-up price across team and individual entry.
    public let fromPrice: Int?
    /// When sign-ups open, resolved against the season's start.
    public var signUpsOpenAt: Date? = nil

    /// The opening while it is still ahead: the badge reads "Opens <date>".
    public var opensLater: Date? { signUpsOpenAt.flatMap { $0 > .now ? $0 : nil } }
}

/// Loads the leagues a business runs, for a "Leagues" section on its page.
@MainActor
@Observable
public final class LeaguesSectionModel {
    public private(set) var status: LoadStatus<[LeagueSummary]> = .idle

    private let host: VerticalsHost
    private let handle: String

    public init(host: VerticalsHost, handle: String) {
        self.host = host
        self.handle = handle
        // Opens on the leagues as they were last time; `load` refreshes them
        // in place.
        if let cached = host.client.cached(BusinessLeaguesQuery(variables: .init(handle: handle))) {
            status = .loaded(Self.leagues(from: cached))
        }
    }

    public var leagues: [LeagueSummary] {
        if case .loaded(let leagues) = status { return leagues }
        return []
    }

    public func load() async {
        if case .idle = status { status = .loading }
        do {
            let data = try await host.client.run(BusinessLeaguesQuery(variables: .init(handle: handle)))
            let leagues = Self.leagues(from: data)
            if case .loaded(let current) = status, current == leagues { return }
            status = .loaded(leagues)
        } catch {
            // A failed refresh keeps the leagues already on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func leagues(from data: BusinessLeaguesQuery.Data) -> [LeagueSummary] {
        let leagues = (data.business?.leagues.nodes ?? []).map { node in
            let availability = node.divisions.map {
                DivisionAvailability(
                    registration: $0.registration,
                    isFull: $0.isFull,
                    isFullIndividuals: $0.isFullIndividuals
                )
            }
            let prices = [node.registration.price?.team, node.registration.price?.individual]
                .compactMap { $0 }
            return LeagueSummary(
                id: node.id,
                name: node.name,
                sport: LeagueFormat.sport(node.type),
                season: LeagueFormat.season(start: node.startDate, end: node.endDate),
                locationName: node.availableLocations.first?.name,
                imageURL: node.coverImage?.url.flatMap(URL.init(string:)),
                thumbHash: node.coverImage?.thumbhash,
                state: availability.registrationState,
                fromPrice: prices.min(),
                signUpsOpenAt: node.registration.opensAt?.resolve(start: node.startDate)
            )
        }
        // Open leagues first, the way the web's list leads with what a
        // visitor can still join.
        return leagues.sorted { lhs, rhs in
            (lhs.state == .open ? 0 : 1) < (rhs.state == .open ? 0 : 1)
        }
    }
}

// MARK: - League page

public struct LeagueDivision: Identifiable, Sendable, Hashable {
    /// One team's row (`StandingsEntry`), in the order the server ranked it.
    public struct Standing: Identifiable, Sendable, Hashable {
        public let teamId: ID
        public let teamName: String
        /// The team's badge, as the match rows draw it.
        public var mark: TeamMark
        /// The shared place: teams the tiebreakers can't separate read
        /// "6, 6, 8".
        public var rank: Int
        public var wins: Int
        public var losses: Int
        public var draws = 0
        public var played: Int
        public var forfeitWins = 0
        public var forfeitLosses = 0
        public var points = 0
        public var setsWon = 0
        public var setsLost = 0
        public var scoreFor = 0
        public var scoreAgainst = 0
        /// The last five counted results, oldest first.
        public var form: [StandingsFormGame] = []
        public var id: ID { teamId }

        public init(
            teamId: ID,
            teamName: String,
            mark: TeamMark? = nil,
            rank: Int,
            wins: Int,
            losses: Int,
            draws: Int = 0,
            played: Int,
            forfeitWins: Int = 0,
            forfeitLosses: Int = 0,
            points: Int = 0,
            setsWon: Int = 0,
            setsLost: Int = 0,
            scoreFor: Int = 0,
            scoreAgainst: Int = 0,
            form: [StandingsFormGame] = []
        ) {
            self.teamId = teamId
            self.teamName = teamName
            self.mark = mark ?? TeamMark(name: teamName, abbreviation: nil)
            self.rank = rank
            self.wins = wins
            self.losses = losses
            self.draws = draws
            self.played = played
            self.forfeitWins = forfeitWins
            self.forfeitLosses = forfeitLosses
            self.points = points
            self.setsWon = setsWon
            self.setsLost = setsLost
            self.scoreFor = scoreFor
            self.scoreAgainst = scoreAgainst
            self.form = form
        }

        /// The number behind `column`; the differences are computed here.
        public func value(for column: StandingsColumn) -> Int {
            switch column {
            case .played: played
            case .wins: wins
            case .losses: losses
            case .draws: draws
            case .forfeitWins: forfeitWins
            case .forfeitLosses: forfeitLosses
            case .points: points
            case .setsWon: setsWon
            case .setsLost: setsLost
            case .setDifference: setsWon - setsLost
            case .scoreFor: scoreFor
            case .scoreAgainst: scoreAgainst
            case .scoreDifference: scoreFor - scoreAgainst
            }
        }
    }

    public let id: ID
    public let name: String
    let availability: DivisionAvailability
    public let teamIds: Set<ID>
    public let standings: [Standing]

    public init(id: ID, name: String, teamIds: Set<ID>, standings: [Standing]) {
        self.id = id
        self.name = name
        self.availability = .closed
        self.teamIds = teamIds
        self.standings = standings
    }

    init(id: ID, name: String, availability: DivisionAvailability, teamIds: Set<ID>, standings: [Standing]) {
        self.id = id
        self.name = name
        self.availability = availability
        self.teamIds = teamIds
        self.standings = standings
    }

    public var acceptsTeams: Bool { availability.acceptsTeams }
    public var acceptsIndividuals: Bool { availability.acceptsIndividuals }
    public var isFull: Bool { availability.isFull }
}

public struct LeagueTeamRef: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let playerCount: Int
    let divisionIds: Set<ID>
}

public struct LeagueDetail: Sendable {
    public let id: ID
    public let name: String
    public let sport: String?
    public let description: String?
    public let season: String?
    public let imageURL: URL?
    public let businessId: ID?
    public let businessName: String?
    /// The business-mode key a paid entry is confirmed with.
    let stripePublishableKey: String?
    public let locationNames: [String]
    public let teamPrice: Int?
    public let individualPrice: Int?
    public let divisions: [LeagueDivision]
    /// Every team the viewer is on; empty when signed out.
    public let viewerTeams: [LeagueTeamRef]
    let blocks: [RegistrationBlockData]
    /// When sign-ups open, resolved against the season's start.
    public var signUpsOpenAt: Date? = nil
    /// Sign-ups closed by hand, for the whole league.
    public var signUpsClosed = false
    /// Booked as a whole (`schedule` scope) rather than session by session.
    public var bookedAsWhole = true
    /// The standings' columns and rules, for every division's table and the
    /// one legend under them.
    public var standingsTable: StandingsTableShape = .fallback
    /// The season's first and last days.
    public var startsOn: Date?
    public var endsOn: Date?
    /// When sign-ups close; one after the start is how a business allows
    /// late sign-ups.
    public var signUpsCloseAt: Date?

    /// "Sep 17 – Dec 3 · Thursdays": the season in people's words.
    public var seasonLine: String? { LeagueFormat.seasonLine(start: startsOn, end: endsOn) }

    /// The season is under way and sign-ups don't run past its start.
    public func startedWithoutLateSignUps(now: Date = .now) -> Bool {
        guard let startsOn, startsOn.isAtOrBefore(now) else { return false }
        return !(signUpsCloseAt.map { $0 > now } ?? false)
    }

    /// The full-width Sign up bar: never for someone already in the league,
    /// and not once it has started unless late sign-ups are allowed.
    public func offersSignUp(now: Date = .now) -> Bool {
        !isMember && state == .open && !signUpsNotOpenYet && !startedWithoutLateSignUps(now: now)
    }

    public var state: LeagueRegistrationState { divisions.map(\.availability).registrationState }

    /// Sign-ups not open yet, or closed: the page offers "Notify me when
    /// sign-ups open" in place of Sign up — the web's `signUpsAlertOffered`.
    public var offersSignUpsAlert: Bool {
        SignUpsAlertRule.offered(bookedAsWhole: bookedAsWhole, closed: signUpsClosed, opensAt: signUpsOpenAt)
    }

    /// Sign-ups haven't opened: marked closed, or open with the opening still
    /// ahead. Registration waits until then, as on the web.
    public var signUpsNotOpenYet: Bool { signUpsClosed || opensLater != nil }

    /// The opening while it is still ahead — the web's `registrationNotOpenYet`.
    /// Until then nothing reads Open.
    public var opensLater: Date? { signUpsOpenAt.flatMap { $0 > .now ? $0 : nil } }

    /// The viewer's teams that play in this league.
    public var memberTeams: [LeagueTeamRef] {
        let divisionIds = Set(divisions.map(\.id))
        return viewerTeams.filter { !$0.divisionIds.isDisjoint(with: divisionIds) }
    }

    /// Members see the schedule and standings; a visitor sees the overview and
    /// a sign-up button, as on the web's league page.
    public var isMember: Bool { !memberTeams.isEmpty }
}

@MainActor
@Observable
public final class LeagueModel {
    public private(set) var status: LoadStatus<LeagueDetail> = .idle

    let host: VerticalsHost
    public let leagueId: ID

    public init(host: VerticalsHost, leagueId: ID) {
        self.host = host
        self.leagueId = leagueId
        // Opens on the league as it was last time; `load` refreshes it in place.
        if let cached = host.client.cached(LeagueDetailsQuery(variables: .init(id: leagueId))),
           let detail = Self.detail(from: cached) {
            status = .loaded(detail)
        }
    }

    public var detail: LeagueDetail? {
        if case .loaded(let detail) = status { return detail }
        return nil
    }

    public func load() async {
        if detail == nil { status = .loading }
        do {
            let data = try await host.client.run(LeagueDetailsQuery(variables: .init(id: leagueId)))
            guard let detail = Self.detail(from: data) else {
                status = .failed(L10n.string("league.notFound"))
                return
            }
            status = .loaded(detail)
        } catch {
            // A failed refresh keeps the league already on screen.
            if detail != nil { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func detail(from data: LeagueDetailsQuery.Data) -> LeagueDetail? {
        guard let activity = data.activity else { return nil }
        let startsOn = LeagueFormat.day(activity.startDate)
        let closesAt = activity.registration.closesAt?.resolve(start: activity.startDate)
        let deadlinePassed = DivisionAvailability.deadlinePassed(closesAt: closesAt, startsOn: startsOn)
        let divisions = activity.divisions.map { division in
            LeagueDivision(
                id: division.id,
                name: division.name,
                availability: deadlinePassed ? .closed : DivisionAvailability(
                    registration: division.registration,
                    isFull: division.isFull,
                    isFullIndividuals: division.isFullIndividuals
                ),
                teamIds: Set(division.teams.map(\.id)),
                standings: division.standings.map(\.standing)
            )
        }
        return LeagueDetail(
            id: activity.id,
            name: activity.name,
            sport: LeagueFormat.sport(activity.type),
            description: activity.description,
            season: LeagueFormat.season(start: activity.startDate, end: activity.endDate),
            imageURL: activity.coverImage?.url.flatMap(URL.init(string:)),
            businessId: activity.business?.id,
            businessName: activity.business?.name,
            stripePublishableKey: activity.stripePublishableKey,
            locationNames: activity.availableLocations.map(\.name),
            teamPrice: LeagueFormat.currentPrice(
                base: activity.registration.price?.team,
                tiers: activity.teamRegistrationPriceTiers
            ),
            individualPrice: LeagueFormat.currentPrice(
                base: activity.registration.price?.individual,
                tiers: activity.individualRegistrationPriceTiers
            ),
            divisions: divisions,
            viewerTeams: (data.me?.teams ?? []).map {
                LeagueTeamRef(
                    id: $0.id,
                    name: $0.name,
                    playerCount: $0.playerCount,
                    divisionIds: Set($0.divisions.map(\.id))
                )
            },
            blocks: activity.registrationBlocks,
            signUpsOpenAt: activity.registration.opensAt?.resolve(start: activity.startDate),
            signUpsClosed: activity.registration.status == "closed",
            bookedAsWhole: activity.registration.scope != "session",
            standingsTable: activity.standingsTable?.shape ?? .fallback,
            startsOn: startsOn,
            endsOn: LeagueFormat.day(activity.endDate),
            signUpsCloseAt: closesAt
        )
    }
}

// MARK: - Fixtures

public struct LeagueFixture: Identifiable, Sendable, Hashable {
    public enum Outcome: Sendable, Hashable {
        case scheduled
        case postponed
        case forfeit(winner: String?)
        /// A played result. `pending` when it awaits staff approval.
        /// Scores are nil when the result was recorded without them.
        case final(home: Int?, away: Int?, winner: ScoreSheet.Side?, pending: Bool)
        case cancelled
    }

    public let id: ID
    public let startAt: Date?
    public let endAt: Date?
    public let homeName: String?
    public let awayName: String?
    /// Each side's competitor id — a team's id for a team fixture, so a
    /// side's lineup is the one whose `teamId` matches.
    public let homeId: ID?
    public let awayId: ID?
    /// Each side's badge: abbreviation on its colours, or neutral.
    public let homeMark: TeamMark?
    public let awayMark: TeamMark?
    public let title: String
    /// The session's own name: a mirrored league's "Week 6 · Double Gym B",
    /// read by ``label`` and ``whereLine``.
    public let name: String?
    public let locationName: String?
    public let isViewerBooked: Bool
    public let outcome: Outcome
    /// The side the row emphasizes: a played match's winner, or the side
    /// that did not forfeit. Nil before play, for a draw and for a double
    /// forfeit.
    public let winningSide: ScoreSheet.Side?
    /// One chip per set — only for a series of two or more sets, every one
    /// with a game recorded. A result synced with set winners alone has none.
    public let setScores: [SetScore]
    /// The session's own status: `scheduled`, `cancelled`, `completed`…
    public let sessionStatus: String
    /// The viewer's place in one of the lineups, as the schedule selects it:
    /// nil when they hold none, or when the document did not ask.
    let viewerSpot: ViewerAnswer?

    /// What the viewer has said about a fixture, and whether they may say it
    /// from the row — the web's `viewerAnswer`.
    public struct ViewerAnswer: Sendable, Hashable {
        public let answer: FixtureAnswer?
        /// The viewer may record their own answer.
        public let canRespond: Bool
        /// A captain wrote the answer down on the viewer's behalf.
        public let relayed: Bool
    }

    /// The row's "are you playing?" state, after the web's `viewerAnswer`:
    /// nil for a fixture that has started (a row about a played game is
    /// about its result), one that is cancelled or completed, and one the
    /// viewer holds no place in. `given` is an answer the viewer just gave
    /// from the row, shown at once and never as a captain's.
    public func viewerAnswer(now: Date = .now, given: FixtureAnswer? = nil) -> ViewerAnswer? {
        guard let startAt, startAt > now else { return nil }
        guard sessionStatus != "cancelled", sessionStatus != "completed" else { return nil }
        guard let viewerSpot else { return nil }
        guard let given else { return viewerSpot }
        return ViewerAnswer(answer: given, canRespond: viewerSpot.canRespond, relayed: false)
    }

    /// Whether the row draws the answer control: an answer it may take.
    public func offersAnswer(now: Date = .now, given: FixtureAnswer? = nil) -> Bool {
        viewerAnswer(now: now, given: given)?.canRespond == true
    }

    /// One set's points, home and away, for the row's set chips.
    public struct SetScore: Sendable, Hashable, Identifiable {
        public let id: ID
        public let number: Int
        public let home: Int
        public let away: Int
        public let winner: ScoreSheet.Side?
    }

    init(
        id: ID,
        name: String?,
        startAt: Date?,
        endAt: Date?,
        status: String,
        locationName: String?,
        isViewerBooked: Bool,
        match: MatchData?,
        shape: ScoreSheetShape = .sets
    ) {
        self.id = id
        self.startAt = startAt
        self.endAt = endAt
        self.homeName = match?.homeCompetitor?.name
        self.awayName = match?.awayCompetitor?.name
        self.homeId = match?.homeCompetitor?.id
        self.awayId = match?.awayCompetitor?.id
        self.homeMark = match?.homeCompetitor?.mark
        self.awayMark = match?.awayCompetitor?.mark
        if let home = homeName, let away = awayName {
            title = String(format: L10n.string("league.fixture.versus %@ %@"), home, away)
        } else {
            title = name ?? L10n.string("league.fixture.untitled")
        }
        self.name = name
        self.locationName = locationName
        self.isViewerBooked = isViewerBooked
        outcome = Self.outcome(status: status, match: match, shape: shape)
        winningSide = Self.winningSide(outcome: outcome, forfeitedBy: match?.forfeitedBy)
        setScores = Self.setScores(match: match, shape: shape)
        sessionStatus = status
        viewerSpot = (match?.viewerLineups ?? []).lazy
            .compactMap { $0.players.first(where: \.isViewer) }
            .first
            .map { player in
                ViewerAnswer(
                    answer: player.response.flatMap { FixtureAnswer(rawValue: $0.status) },
                    canRespond: player.viewerCanRespond,
                    relayed: player.response?.recordedBy != nil
                )
            }
    }

    /// The round and court the fixture's name carries.
    public var label: LeagueFixtureLabel { LeagueFixtureLabel(name: name) }

    /// The meta line's "where": the venue and the court from the name,
    /// "Lycée Claudel · Double Gym B".
    public var whereLine: String? { LeagueFixtureLabel.where(venue: locationName, name: name) }

    /// The meta line's "when": the time alone under a list's day heading,
    /// else the date and time ("Thu, Sep 17 · 9:45 PM"), in the app's
    /// language — the league match rows' meta lines.
    public func when(underDayHeader: Bool, locale: Locale = SessionsDateFormat.locale) -> String? {
        guard let startAt else { return nil }
        if underDayHeader {
            return SessionsDateFormat.time(startAt, locale: locale)
        }
        return SessionsDateFormat.shortDayAndTime(startAt, locale: locale)
    }

    /// What a forfeit puts where a side's score sits.
    public enum ForfeitMark: Sendable, Hashable {
        /// "W": the side that showed up.
        case won
        /// "FF": the side that forfeited — both, for a double forfeit.
        case forfeited
    }

    /// A forfeit's mark for one side, in the score's place, as the league
    /// match rows draw it. Nil for any other outcome.
    public func forfeitMark(for side: ScoreSheet.Side) -> ForfeitMark? {
        guard case .forfeit = outcome else { return nil }
        return winningSide == side ? .won : .forfeited
    }

    /// The competitor id of one side.
    public func competitorId(_ side: ScoreSheet.Side) -> ID? {
        side == .home ? homeId : awayId
    }

    static func winningSide(outcome: Outcome, forfeitedBy: String?) -> ScoreSheet.Side? {
        switch outcome {
        case .final(_, _, let winner, _):
            return winner
        case .forfeit:
            switch forfeitedBy {
            case "home": return .away
            case "away": return .home
            default: return nil
            }
        default:
            return nil
        }
    }

    /// The set chips, per the league match-row rules: only
    /// for a played series whose every set has at least one game. A one-game
    /// set shows that game's points; a set of several games (tennis) shows
    /// the games each side won.
    static func setScores(match: MatchData?, shape: ScoreSheetShape) -> [SetScore] {
        guard let match, match.hasResultScore, match.forfeitedBy == nil, match.postponedAt == nil,
              shape == .sets, match.sets.count > 1,
              match.sets.allSatisfy({ !$0.games.isEmpty }) else { return [] }
        return match.sets.enumerated().map { index, set in
            let home: Int
            let away: Int
            if set.games.count == 1, let game = set.games.first {
                home = game.scoreUs
                away = game.scoreThem
            } else {
                home = set.games.filter { $0.scoreUs > $0.scoreThem }.count
                away = set.games.filter { $0.scoreThem > $0.scoreUs }.count
            }
            return SetScore(
                id: set.id,
                number: index + 1,
                home: home,
                away: away,
                winner: setWinner(set, home: home, away: away)
            )
        }
    }

    /// A set's recorded winner, else whoever scored more in it.
    static func setWinner(_ set: MatchData.Segment, home: Int, away: Int) -> ScoreSheet.Side? {
        switch set.winner {
        case "us": return .home
        case "them": return .away
        default: return home > away ? .home : away > home ? .away : nil
        }
    }

    /// The row's state and numbers — the league match rows' shared rule
    /// table. Precedence: forfeit,
    /// postponed, cancelled, played, not played.
    static func outcome(status: String, match: MatchData?, shape: ScoreSheetShape) -> Outcome {
        if let side = match?.forfeitedBy {
            let winner: String? = switch side {
            case "home": match?.awayCompetitor?.name
            case "away": match?.homeCompetitor?.name
            default: nil
            }
            return .forfeit(winner: winner)
        }
        if match?.postponedAt != nil { return .postponed }
        if status == "cancelled" { return .cancelled }
        guard let match else { return .scheduled }
        if match.hasResultScore {
            var home = 0
            var away = 0
            let series = shape == .sets && match.sets.count > 1
            for set in match.sets {
                let us = set.games.reduce(0) { $0 + $1.scoreUs }
                let them = set.games.reduce(0) { $0 + $1.scoreThem }
                if series {
                    // A synced result carries set winners without points.
                    switch setWinner(set, home: us, away: them) {
                    case .home?: home += 1
                    case .away?: away += 1
                    case nil: break
                    }
                } else {
                    home += us
                    away += them
                }
            }
            // Sets won count even without points; a lone set or a timed game
            // has a score only when points were recorded.
            let scored = series || match.sets.contains { !$0.games.isEmpty }
            return .final(
                home: scored ? home : nil,
                away: scored ? away : nil,
                winner: match.winner == "us" ? .home : match.winner == "them" ? .away : nil,
                pending: match.reviewStatus == "pending"
            )
        }
        return .scheduled
    }
}

@MainActor
@Observable
public final class LeagueScheduleModel {
    public private(set) var fixtures: [LeagueFixture] = []
    public private(set) var isLoading = false
    public private(set) var hasMore = true
    public private(set) var error: String?
    /// When set, only this team's fixtures.
    public var teamFilter: ID? {
        didSet { if teamFilter != oldValue { Task { await reload() } } }
    }

    /// Answers the viewer gave from a row, by fixture, shown before (and
    /// instead of) a refetch that would drop every page after the first.
    public private(set) var givenAnswers: [ID: FixtureAnswer] = [:]
    /// Fixtures whose answer is on its way.
    public private(set) var answering: Set<ID> = []
    /// What the last answer did, for the toast.
    public var toast: Toast?

    private let host: VerticalsHost
    private let leagueId: ID
    private var cursor: String?

    /// The first page on screen is the one kept from last time, not yet
    /// refetched.
    private var showingKeptPage = false

    public init(host: VerticalsHost, leagueId: ID) {
        self.host = host
        self.leagueId = leagueId
        // Opens on the first page as it was last time; `refresh` swaps the
        // fresh one in without a skeleton between.
        if let cached = host.client.cached(Self.firstPageQuery(leagueId: leagueId, teamFilter: nil)),
           let connection = cached.activity?.sessions {
            fixtures = connection.nodes.map(Self.fixture)
            cursor = connection.pageInfo.endCursor
            hasMore = connection.pageInfo.hasNextPage
            showingKeptPage = true
        }
    }

    private static func firstPageQuery(leagueId: ID, teamFilter: ID?) -> LeagueScheduleQuery {
        LeagueScheduleQuery(variables: .init(
            id: leagueId,
            after: nil,
            filter: teamFilter.map { .init(competitor: [EntityRef(id: $0)]) }
        ))
    }

    /// Loads the schedule when the list appears: from the top when nothing
    /// is on screen, or quietly over the page kept from last time.
    public func loadIfNeeded() async {
        if fixtures.isEmpty {
            await reload()
        } else if showingKeptPage {
            await refresh()
        }
    }

    /// Refetches the first page in place of the kept one, leaving it on
    /// screen until the answer arrives and when the refetch fails.
    private func refresh() async {
        guard !isLoading else { return }
        do {
            let data = try await host.client.run(Self.firstPageQuery(leagueId: leagueId, teamFilter: teamFilter))
            guard showingKeptPage, let connection = data.activity?.sessions else { return }
            showingKeptPage = false
            let fresh = connection.nodes.map(Self.fixture)
            if fresh != fixtures { fixtures = fresh }
            cursor = connection.pageInfo.endCursor
            hasMore = connection.pageInfo.hasNextPage
            error = nil
        } catch {
            // The kept page stays; the next appearance tries again.
        }
    }

    public func reload() async {
        showingKeptPage = false
        cursor = nil
        hasMore = true
        fixtures = []
        // A fresh page carries every settled answer; keep only those still
        // on their way.
        givenAnswers = givenAnswers.filter { answering.contains($0.key) }
        await loadMore()
    }

    /// The row's answer state for `fixture`, with the viewer's own answer
    /// from the row laid over the page's.
    public func viewerAnswer(for fixture: LeagueFixture, now: Date = .now) -> LeagueFixture.ViewerAnswer? {
        fixture.viewerAnswer(now: now, given: givenAnswers[fixture.id])
    }

    /// Records the viewer's own answer from a row. It shows at once and
    /// rolls back, with the reason in a toast, when the server refuses it.
    /// Intent only: it books and cancels nothing.
    public func respond(_ answer: FixtureAnswer, to fixture: LeagueFixture) async {
        guard !answering.contains(fixture.id) else { return }
        let previous = givenAnswers[fixture.id]
        givenAnswers[fixture.id] = answer
        answering.insert(fixture.id)
        defer { answering.remove(fixture.id) }
        let failure: String?
        do {
            failure = try await host.client.run(RecordFixtureResponseMutation(variables: .init(
                session: EntityRef(id: fixture.id),
                status: answer.rawValue,
                participant: nil
            ))).recordFixtureResponse.errors.combinedMessage
        } catch {
            givenAnswers[fixture.id] = previous
            if !error.isCancellation {
                toast = .critical(L10n.string("leagues.answer.saveFailed", table: .leagues), detail: error.userFacingMessage)
            }
            return
        }
        if let failure {
            givenAnswers[fixture.id] = previous
            toast = .critical(L10n.string("leagues.answer.saveFailed", table: .leagues), detail: failure)
        } else {
            toast = Toast(L10n.format("leagues.answer.saved %@", table: .leagues, answer.label))
        }
    }

    public func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await host.client.run(LeagueScheduleQuery(variables: .init(
                id: leagueId,
                after: cursor,
                filter: teamFilter.map { .init(competitor: [EntityRef(id: $0)]) }
            )))
            guard let connection = data.activity?.sessions else {
                hasMore = false
                return
            }
            fixtures += connection.nodes.map(Self.fixture)
            cursor = connection.pageInfo.endCursor
            hasMore = connection.pageInfo.hasNextPage
            error = nil
        } catch {
            if error.isCancellation { return }
            self.error = error.userFacingMessage
        }
    }

    private static func fixture(_ node: LeagueScheduleQuery.Data.Activity.Session) -> LeagueFixture {
        LeagueFixture(
            id: node.id,
            name: node.name,
            startAt: node.startAt?.date,
            endAt: node.endAt?.date,
            status: node.status,
            locationName: node.location?.name,
            isViewerBooked: node.myBooking != nil,
            match: node.match,
            // The row's score adds up the way the fixture's own rules
            // do: set wins for a series, points for a timed game.
            shape: ScoreSheetRules(
                scoringFamily: node.rules?.scoringFamily,
                winAt: node.rules?.winAt,
                setCap: node.rules?.setCap,
                periodCount: node.rules?.periodRules?.count,
                periodKind: node.rules?.periodRules?.kind,
                fixedSetCount: node.rules?.fixedSetCount
            ).shape
        )
    }
}

public struct FixtureDetail: Sendable {
    public let fixture: LeagueFixture
    public let leagueName: String?
    public let locationAddress: String?
    public let rules: ScoreSheetRules
    public let viewerCanReport: Bool
    public let isPostponed: Bool
    public let hasResult: Bool
    public let reviewPending: Bool
    public let disputeReason: String?
    /// Per-row scores of a recorded result, for the score table.
    public let rows: [(home: Int, away: Int)]
    /// An open dispute is with the organizer: the result is under review.
    public var isDisputed: Bool = false
    /// A captain may contest a recorded result that is not already pending
    /// approval or under review — the web's `viewerCanDisputeMatch`.
    public var canDispute: Bool = false
    /// The sides the viewer may see, theirs first.
    public var lineups: [FixtureLineup] = []
    var substitutePolicy: SubstitutePolicyData?

    /// The lineup of one side, when the viewer may see it: the one whose
    /// team is that side's competitor.
    public func lineup(for side: ScoreSheet.Side) -> FixtureLineup? {
        guard let id = fixture.competitorId(side) else { return nil }
        return lineups.first { $0.teamId == id }
    }
}

@MainActor
@Observable
public final class FixtureModel {
    public private(set) var status: LoadStatus<FixtureDetail> = .idle
    public private(set) var isSubmitting = false
    public var actionError: String?
    /// What the last action did, for the toast.
    public var toast: Toast?

    let host: VerticalsHost
    public let fixtureId: ID

    public init(host: VerticalsHost, fixtureId: ID) {
        self.host = host
        self.fixtureId = fixtureId
        // Opens on the fixture as it was last time; `load` refreshes it in place.
        if let cached = host.client.cached(LeagueFixtureQuery(variables: .init(id: fixtureId))),
           let detail = Self.detail(from: cached) {
            status = .loaded(detail)
        }
    }

    public var detail: FixtureDetail? {
        if case .loaded(let detail) = status { return detail }
        return nil
    }

    public func load() async {
        if detail == nil { status = .loading }
        do {
            let data = try await host.client.run(LeagueFixtureQuery(variables: .init(id: fixtureId)))
            guard let detail = Self.detail(from: data) else {
                status = .failed(L10n.string("league.fixture.notFound"))
                return
            }
            status = .loaded(detail)
        } catch {
            // A failed refresh keeps the fixture already on screen.
            if detail != nil { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func detail(from data: LeagueFixtureQuery.Data) -> FixtureDetail? {
        guard let session = data.session else { return nil }
        let rules = ScoreSheetRules(
            scoringFamily: session.rules?.scoringFamily,
            winAt: session.rules?.winAt,
            setCap: session.rules?.setCap,
            periodCount: session.rules?.periodRules?.count,
            periodKind: session.rules?.periodRules?.kind,
            fixedSetCount: session.rules?.fixedSetCount
        )
        let match = session.match
        var detail = FixtureDetail(
            fixture: LeagueFixture(
                id: session.id,
                name: session.name,
                startAt: session.startAt?.date,
                endAt: session.endAt?.date,
                status: session.status,
                locationName: session.location?.name,
                isViewerBooked: false,
                match: match,
                shape: rules.shape
            ),
            leagueName: session.activity?.name,
            locationAddress: session.location?.address,
            rules: rules,
            viewerCanReport: match?.viewerCanReport ?? false,
            isPostponed: match?.postponedAt != nil,
            hasResult: match?.hasResultScore == true || match?.forfeitedBy != nil,
            reviewPending: match?.reviewStatus == "pending",
            disputeReason: match?.dispute.flatMap { $0.resolved ? nil : $0.reason },
            rows: (match?.sets ?? []).map { set in
                (
                    home: set.games.reduce(0) { $0 + $1.scoreUs },
                    away: set.games.reduce(0) { $0 + $1.scoreThem }
                )
            }
        )
        let openDispute = match?.dispute.map { !$0.resolved } ?? false
        detail.isDisputed = openDispute || match?.reviewStatus == "disputed"
        detail.canDispute = (match?.viewerCanReport ?? false)
            && match?.hasResultScore == true
            && match?.reviewStatus == "none"
        detail.lineups = FixtureLineup.ordered((match?.lineups ?? []).map(FixtureLineup.init))
        detail.substitutePolicy = session.activity?.substitutePolicy
        return detail
    }

    /// Reports a played result. Returns true on success.
    public func reportScore(_ sheet: ScoreSheet) async -> Bool {
        guard let payload = sheet.payload() else { return false }
        return await perform {
            try await self.host.client.run(ReportMatchScoreMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                winner: payload.winner?.rawValue,
                drawn: payload.winner == nil,
                sets: payload.sets
            ))).reportMatchScore.errors
        }
    }

    public enum ForfeitSide: String, Sendable, CaseIterable {
        case home, away, both
    }

    public func reportForfeit(_ side: ForfeitSide) async -> Bool {
        await perform {
            try await self.host.client.run(ReportMatchForfeitMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                forfeitedBy: side.rawValue
            ))).reportMatchForfeit.errors
        }
    }

    public func setPostponed(_ postponed: Bool) async -> Bool {
        await perform {
            try await self.host.client.run(ReportMatchPostponedMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                postponed: postponed
            ))).reportMatchPostponed.errors
        }
    }

    func perform(_ operation: @escaping () async throws -> [OperationErrorData]) async -> Bool {
        isSubmitting = true
        actionError = nil
        defer { isSubmitting = false }
        do {
            if let message = try await operation().combinedMessage {
                actionError = message
                return false
            }
            await load()
            return true
        } catch {
            actionError = error.userFacingMessage
            return false
        }
    }
}

// MARK: - Sign-up

@MainActor
@Observable
public final class LeagueSignUpModel {
    public enum Mode: Hashable, Sendable {
        case team
        case individual
    }

    public enum TeamChoice: Hashable, Sendable {
        case existing(ID)
        case new
    }

    public enum Phase: Sendable, Equatable {
        case editing
        case submitting
        case completed(teamId: ID?, divisionName: String?)
    }

    public let detail: LeagueDetail
    public var divisionId: ID? {
        didSet { reconcileMode() }
    }
    public var mode: Mode = .team {
        didSet { form.registrationType = mode == .team ? .team : .individual }
    }
    public var teamChoice: TeamChoice = .new
    public var newTeamName = ""
    /// The drafted team's icon, uploaded but not attached until `createTeam`.
    public var newTeamIcon: TeamIconImage?
    public private(set) var isUploadingIcon = false
    public let form: RegistrationForm
    public private(set) var phase: Phase = .editing
    /// Paid for but not yet fulfilled; the next submit only completes it.
    @ObservationIgnored private var paidPurchase: ID?
    public var error: String?
    /// The last refusal was a division's, and the server found another of the
    /// league's divisions that could still take the entry. The sheet offers
    /// "Pick a different one" under it while this sheet has one to offer.
    private var refusalOffersOtherDivision = false
    /// The entry modes checkout turned away from each division while the
    /// sheet was up. The division stays in the picker, unavailable for those
    /// modes only: a division out of team places can still take a free agent.
    public private(set) var refusedModes: [ID: Set<Mode>] = [:]
    /// The divisions as the league read after a refusal, on fresh capacity and
    /// team counts — as the web sheet re-reads the league when it goes back to
    /// its divisions. Empty until that read lands (or when it fails).
    private var freshDivisions: [ID: LeagueDivision] = [:]

    private let host: VerticalsHost

    public init(host: VerticalsHost, detail: LeagueDetail) {
        self.host = host
        self.detail = detail
        self.form = RegistrationForm(data: detail.blocks, registrationType: .team)
        divisionId = detail.divisions.first(where: { $0.acceptsTeams || $0.acceptsIndividuals })?.id
        // Observers don't run during init, so settle what they would have.
        reconcileMode()
        form.registrationType = mode == .team ? .team : .individual
        if let team = eligibleTeams.first { teamChoice = .existing(team.id) }
    }

    /// Every division, as the web sheet's picker lists them: one that can't
    /// take the entry stays in place, disabled and tagged with why. After a
    /// refusal, as the league read again — so the division that just filled
    /// doesn't read "Full" beside the team count the sheet opened on.
    public var pickerDivisions: [LeagueDivision] { detail.divisions.map { freshDivisions[$0.id] ?? $0 } }

    /// Why a division can't be picked for the entry being made — `.full` or
    /// `.closed`, the web sheet's tags — or nil while it can be. A division
    /// stays pickable while it takes the other kind of entry (choosing it
    /// switches the mode, as before), unless checkout turned this kind of
    /// entry away from it.
    public func unavailability(_ division: LeagueDivision) -> LeagueRegistrationState? {
        let availability = availability(of: division)
        let refused = refusedModes[division.id]?.contains(mode) == true
        guard refused || !availability.acceptsEntries else { return nil }
        // Turned away while, as last read, it still takes entries — the other
        // kind, or the league couldn't be read again: out of places, the
        // refusal a sheet left open meets most.
        if availability.acceptsEntries || availability.isFull { return .full }
        return .closed
    }

    /// Whether the division takes this kind of entry now: as last read, less
    /// what checkout turned away while the sheet was up.
    func accepts(_ division: LeagueDivision, _ mode: Mode) -> Bool {
        if refusedModes[division.id]?.contains(mode) == true { return false }
        let availability = availability(of: division)
        return mode == .team ? availability.acceptsTeams : availability.acceptsIndividuals
    }

    private func availability(of division: LeagueDivision) -> DivisionAvailability {
        freshDivisions[division.id]?.availability ?? division.availability
    }

    /// The divisions "Pick a different one" can hand the entry to.
    private var otherDivisions: [LeagueDivision] {
        detail.divisions.filter { unavailability($0) == nil && accepts($0, mode) }
    }

    /// "Pick a different one" shows under the refusal: the server found a
    /// division that can take the entry, and this sheet has one to offer.
    public var offersOtherDivision: Bool {
        refusalOffersOtherDivision && !otherDivisions.isEmpty
    }

    /// "Pick a different one": puts the refusal away and hands the choice of
    /// division back to the buyer — the one other division that can take the
    /// entry is chosen for them, several are left for them to pick. The
    /// refused division stays in the picker, tagged.
    public func pickDifferentDivision() {
        error = nil
        refusalOffersOtherDivision = false
        let remaining = otherDivisions
        divisionId = remaining.count == 1 ? remaining.first?.id : nil
    }

    /// The division picker is drawn: more than one division, or none chosen.
    public var showsDivisionPicker: Bool {
        !detail.divisions.isEmpty && (detail.divisions.count > 1 || divisionId == nil)
    }

    /// Re-reads the league after a division turned the entry away, so the
    /// picker tags it (and every other division) on fresh capacity. A failed
    /// read leaves the picker as it was, the refused division still tagged.
    private func refreshDivisionAvailability() async {
        guard let data = try? await host.client.run(LeagueDetailsQuery(variables: .init(id: detail.id))),
              let fresh = LeagueModel.detail(from: data)
        else { return }
        freshDivisions = Dictionary(fresh.divisions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The chosen division may have closed meanwhile: settle the mode
        // against what it takes now.
        reconcileMode()
    }

    public var division: LeagueDivision? {
        detail.divisions.first { $0.id == divisionId }
    }

    /// The viewer's teams that aren't already entered in the chosen division
    /// (one registration per team per division).
    public var eligibleTeams: [LeagueTeamRef] {
        guard let division else { return detail.viewerTeams }
        return detail.viewerTeams.filter { !division.teamIds.contains($0.id) }
    }

    public var price: Int? {
        mode == .team ? detail.teamPrice : detail.individualPrice
    }

    /// The business takes payments in test mode (every demo business).
    public var isTestMode: Bool { TestCard.isTestMode(publishableKey: detail.stripePublishableKey) }
    /// The test card Sign up pays with in test mode.
    public var testCard: TestCard = .success

    // MARK: A gift card the buyer holds

    /// How the entry is paid: a gift card the buyer holds here (the card
    /// takes what its balance leaves), or their card.
    public enum Funding: Hashable, Sendable {
        case heldGiftCard
        case card
    }

    /// The buyer's gift cards at this league's business with a balance
    /// left, oldest first.
    public internal(set) var heldGiftCards: [HeldGiftCard] = []
    /// The buyer's pick; nil until they make one.
    private var fundingChoice: Funding?

    /// Reads the gift cards the buyer holds at the league's business.
    public func loadHeldGiftCards() async {
        heldGiftCards = await host.heldGiftCards(at: detail.businessId)
    }

    /// The gift card this entry offers as a way to pay, or nil: signed out,
    /// none held, or a free entry.
    public var heldGiftCard: HeldGiftCard? {
        guard host.isSignedIn, let price, price > 0 else { return nil }
        return HeldGiftCard.preferred(heldGiftCards, total: price)
    }

    /// How the entry is paid right now: a held gift card leads, chosen
    /// until the buyer picks their card.
    public var funding: Funding {
        guard heldGiftCard != nil else { return .card }
        return fundingChoice ?? .heldGiftCard
    }

    public func chooseFunding(_ funding: Funding) {
        fundingChoice = funding
    }

    /// What the card is charged beside the held gift card paying: the price
    /// past its balance. 0 while it covers it, or isn't paying.
    public var giftCardRemainder: Int {
        guard funding == .heldGiftCard, let card = heldGiftCard, let price else { return 0 }
        return card.split(total: price).remainder
    }

    /// The held gift card's row line: its last four and balance, or what it
    /// pays and what the card takes.
    public func heldGiftCardDetail(money: (Int) -> String) -> String? {
        guard let card = heldGiftCard, let price else { return nil }
        return card.payDetail(total: price, money: money)
    }

    /// The gift card code the entry spends: the held card's, while it pays.
    var checkoutGiftCardCode: String? {
        funding == .heldGiftCard ? heldGiftCard?.code : nil
    }

    private func reconcileMode() {
        // A division turned this kind of entry away keeps the mode: the
        // refusal stands, tagged in the picker, rather than switching a team
        // captain to a free agent unasked.
        guard let division, unavailability(division) == nil else { return }
        if mode == .team, !accepts(division, .team), accepts(division, .individual) {
            mode = .individual
        } else if mode == .individual, !accepts(division, .individual), accepts(division, .team) {
            mode = .team
        }
        // A team drafted on an attempt the division refused stays chosen: it's
        // in no division yet, so "Pick a different one" doesn't drop it for a
        // blank "Create team" (and a second team of the same name).
        if case .existing(let id) = teamChoice, !teamOptions.contains(where: { $0.id == id }) {
            teamChoice = eligibleTeams.first.map { .existing($0.id) } ?? .new
        }
    }

    /// Uploads a picked picture as the drafted team's icon. Nothing is
    /// attached until the team is created at submit. `nil` data is a picture
    /// that couldn't be read.
    public func uploadNewTeamIcon(_ data: Data?) async {
        // The icon's own error (or none) replaces a division's refusal, so
        // "Pick a different one" isn't left under a message about the icon.
        refusalOffersOtherDivision = false
        guard let data else {
            error = L10n.string("leagues.branding.iconUploadFailed", table: .leagues)
            return
        }
        isUploadingIcon = true
        error = nil
        defer { isUploadingIcon = false }
        do {
            let image = try await host.client.uploadImage(data, contentType: TeamIconCrop.contentType(of: data))
            newTeamIcon = TeamIconImage(id: ID(image.id), url: image.url, thumbhash: image.thumbhash, origin: host.webOrigin)
        } catch {
            if error.isCancellation { return }
            self.error = TeamIconImage.uploadFailureMessage(error)
        }
    }

    public var canSubmit: Bool {
        guard phase == .editing, !isUploadingIcon, let division else { return false }
        // Turned away while the sheet was up: Pay waits for another pick.
        guard accepts(division, mode) else { return false }
        if mode == .team, teamChoice == .new, newTeamName.nilIfBlank == nil { return false }
        return form.isComplete
    }

    public func submit() async {
        guard canSubmit, let division else { return }
        phase = .submitting
        error = nil
        refusalOffersOtherDivision = false
        let entryMode = mode
        var refusedDivision = false

        var teamId: ID?
        if mode == .team {
            switch teamChoice {
            case .existing(let id):
                teamId = id
            case .new:
                do {
                    let result = try await host.client.run(
                        CreateTeamMutation(variables: .init(
                            name: newTeamName.nilIfBlank ?? "",
                            icon: newTeamIcon.map { EntityRef(id: $0.id) }
                        ))
                    ).createTeam
                    if let message = result.errors.combinedMessage {
                        fail(message)
                        return
                    }
                    teamId = result.team?.id
                    // The team exists now even if the entry fails below, so a
                    // retry must pick it rather than drafting a duplicate.
                    if let team = result.team {
                        teamChoice = .existing(team.id)
                        newTeamName = ""
                        newTeamIcon = nil
                        draftedTeams.append(LeagueTeamRef(id: team.id, name: team.name, playerCount: 1, divisionIds: []))
                    }
                } catch {
                    fail(error.userFacingMessage)
                    return
                }
            }
        }

        let entry = LeagueEntryInput(
            division: division.id,
            team: mode == .team ? teamId.map(TeamEntryInput.init(id:)) : nil,
            individual: mode == .individual ? true : nil
        )
        let outcome = await CheckoutRunner.run(
            host: host,
            publishableKey: detail.stripePublishableKey,
            paidPurchase: paidPurchase,
            testCard: testCard,
            mint: LeagueEntryCheckoutMutation(variables: CheckoutInput(
                items: [CheckoutItemInput(entry: entry)],
                formData: form.formData,
                giftCardCode: checkoutGiftCardCode,
                attribution: AttributionStore.shared.input()
            )),
            mintPayload: \.checkout,
            complete: { CompleteLeagueEntryPurchaseMutation(variables: .init(purchase: $0)) },
            completePayload: \.completePurchase,
            onRefused: { errors in
                // The division couldn't take this kind of entry but another
                // can: the way out the web sheet links to, offered under the
                // refusal. The division stays in the picker, unavailable for
                // this kind of entry only.
                if errors.contains(where: \.offersOtherDivisions) {
                    refusedModes[division.id, default: []].insert(entryMode)
                    refusalOffersOtherDivision = true
                    refusedDivision = true
                }
            }
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            if form.hasEmailMarketingBlock, form.emailMarketingConsent, let business = detail.businessId {
                // Best effort: the entry stands whether or not the opt-in lands.
                _ = try? await host.client.run(SetMyEmailMarketingConsentMutation(variables: .init(
                    business: EntityRef(id: business)
                )))
            }
            phase = .completed(teamId: teamId, divisionName: division.name)
        case .canceled:
            phase = .editing
        case .paidButIncomplete(let purchase, let message):
            paidPurchase = purchase
            error = message
            phase = .editing
        case .failed(let message):
            fail(message)
            if refusedDivision { await refreshDivisionAvailability() }
        }
    }

    /// Teams drafted during this sheet, offered alongside the viewer's own.
    public private(set) var draftedTeams: [LeagueTeamRef] = []

    public var teamOptions: [LeagueTeamRef] {
        eligibleTeams + draftedTeams.filter { drafted in !eligibleTeams.contains { $0.id == drafted.id } }
    }

    private func fail(_ message: String) {
        error = message
        phase = .editing
    }
}

// MARK: - Teams

public struct TeamSummary: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let playerCount: Int
    public let isCaptain: Bool
    /// "Rec Volleyball · Tuesday Div A", for each division the team plays in.
    public let leagues: [String]
}

@MainActor
@Observable
public final class MyTeamsModel {
    public private(set) var status: LoadStatus<[TeamSummary]> = .idle

    private let host: VerticalsHost
    /// When set, only teams playing in this business's leagues.
    private let businessHandle: String?

    public init(host: VerticalsHost, businessHandle: String? = nil) {
        self.host = host
        self.businessHandle = businessHandle
        // Opens on the teams as they were last time; `load` refreshes them.
        if host.isSignedIn, let cached = host.client.cached(MyTeamsQuery()) {
            status = .loaded(Self.teams(from: cached, businessHandle: businessHandle))
        }
    }

    public func load() async {
        guard host.isSignedIn else {
            status = .loaded([])
            return
        }
        if case .idle = status { status = .loading }
        do {
            let data = try await host.client.run(MyTeamsQuery())
            let teams = Self.teams(from: data, businessHandle: businessHandle)
            if case .loaded(let current) = status, current == teams { return }
            status = .loaded(teams)
        } catch {
            // A failed refresh keeps the teams already on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func teams(from data: MyTeamsQuery.Data, businessHandle: String?) -> [TeamSummary] {
        (data.me?.teams ?? []).compactMap { team -> TeamSummary? in
            let divisions = team.divisions.filter { division in
                guard let businessHandle else { return true }
                return division.activity?.business?.handle == businessHandle
            }
            if businessHandle != nil, divisions.isEmpty { return nil }
            return TeamSummary(
                id: team.id,
                name: team.name,
                playerCount: team.playerCount,
                isCaptain: team.viewerMember?.role == "captain",
                leagues: divisions.map { division in
                    [division.activity?.name, division.name].compactMap { $0 }.joined(separator: " · ")
                }
            )
        }
    }
}

public struct TeamDetail: Sendable {
    public struct Member: Identifiable, Sendable, Hashable {
        public let id: ID
        public let name: String
        public let role: String
        public var participantId: ID = ID("")
        public var photoURL: URL?
        public var thumbHash: String?
        /// Set while the player is out.
        public var absence: TeamAbsence?
        public var isViewer = false
    }

    /// A league the viewer captains this team in — what a hand-over offers.
    public struct CaptainedLeague: Identifiable, Sendable, Hashable {
        public let id: ID
        public let name: String
    }

    public struct Division: Identifiable, Sendable, Hashable {
        public let id: ID
        public let name: String
        public let leagueId: ID?
        public let leagueName: String?
        public let standings: [LeagueDivision.Standing]
        /// The league's columns and rules, for the table and its legend.
        public var standingsTable: StandingsTableShape = .fallback
    }

    public let id: ID
    public let name: String
    public let playerCount: Int
    public let isMember: Bool
    public let isCaptain: Bool
    public internal(set) var members: [Member]
    public let divisions: [Division]
    public var captainedLeagues: [CaptainedLeague] = []
    public var branding = TeamBranding()

    /// The viewer may set this member's availability: their own, or anyone's
    /// for a captain — as on the web roster.
    public func canSetAvailability(for member: Member) -> Bool {
        member.isViewer || isCaptain
    }

    /// The viewer may hand a captaincy to this member.
    public func canHandOver(to member: Member) -> Bool {
        !captainedLeagues.isEmpty && !member.isViewer
    }
}

@MainActor
@Observable
public final class TeamModel {
    public private(set) var status: LoadStatus<TeamDetail> = .idle
    public private(set) var inviteURL: URL?
    public private(set) var isCreatingInvite = false
    public var error: String?
    /// A save in flight from one of the roster's sheets.
    public internal(set) var isSaving = false
    /// A picked team icon on its way up, from the branding sheet.
    public internal(set) var isUploadingIcon = false
    /// The open sheet's error, shown beside its fields.
    public var actionError: String?
    /// What the last action did, for the toast.
    public var toast: Toast?

    let host: VerticalsHost
    public let teamId: ID

    public init(host: VerticalsHost, teamId: ID) {
        self.host = host
        self.teamId = teamId
        // Opens on the team as it was last time; `load` refreshes it in place.
        if let cached = host.client.cached(TeamDetailsQuery(variables: .init(id: teamId))),
           let detail = Self.detail(from: cached, origin: host.webOrigin) {
            status = .loaded(detail)
        }
    }

    /// Shows a saved absence on `participantId`'s row without waiting for
    /// the team to be read again.
    func showAbsence(_ absence: TeamAbsence?, for participantId: ID) {
        guard case .loaded(var detail) = status else { return }
        detail.members = detail.members.map { member in
            guard member.participantId == participantId else { return member }
            var member = member
            member.absence = absence
            return member
        }
        status = .loaded(detail)
    }

    public func load() async {
        if case .idle = status { status = .loading }
        do {
            let data = try await host.client.run(TeamDetailsQuery(variables: .init(id: teamId)))
            guard let detail = Self.detail(from: data, origin: host.webOrigin) else {
                status = .failed(L10n.string("team.notFound"))
                return
            }
            status = .loaded(detail)
        } catch {
            // A failed refresh — the first one over the kept team, or a
            // refetch after a save — keeps the team on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func detail(from data: TeamDetailsQuery.Data, origin: URL) -> TeamDetail? {
        guard let team = data.team else { return nil }
        // Active members first, captains leading, as the web roster reads.
        let roleOrder = ["captain": 0, "regular": 1, "substitute": 2]
        let members = team.members
            .filter { $0.status != "alumnus" }
            .sorted {
                (roleOrder[$0.role] ?? 3, $0.participant.name) < (roleOrder[$1.role] ?? 3, $1.participant.name)
            }
            .map { member in
                TeamDetail.Member(
                    id: member.id,
                    name: member.participant.name,
                    role: member.role,
                    participantId: member.participant.id,
                    photoURL: member.participant.avatar?.imageURL,
                    thumbHash: member.participant.avatar?.thumbhash,
                    absence: TeamAbsence(member.availability),
                    isViewer: member.participant.id == team.viewerMember?.participant?.id
                )
            }
        var detail = TeamDetail(
            id: team.id,
            name: team.name,
            playerCount: team.playerCount,
            isMember: team.viewerMember != nil,
            isCaptain: !team.viewerCaptainOf.isEmpty || team.viewerMember?.role == "captain",
            members: members,
            divisions: team.divisions.map { division in
                TeamDetail.Division(
                    id: division.id,
                    name: division.name,
                    leagueId: division.activity?.id,
                    leagueName: division.activity?.name,
                    standings: division.standings.map(\.standing),
                    standingsTable: division.activity?.standingsTable?.shape ?? .fallback
                )
            }
        )
        detail.captainedLeagues = team.viewerCaptainOf.map {
            TeamDetail.CaptainedLeague(id: $0.id, name: $0.activity?.name ?? $0.name)
        }
        detail.branding = TeamBranding(
            icon: team.icon.flatMap { icon in
                icon.id.map { TeamIconImage(id: $0, url: icon.url, thumbhash: icon.thumbhash, origin: origin) }
            },
            abbreviation: team.abbreviation?.display ?? "",
            authoredAbbreviation: team.abbreviation?.authored,
            primary: team.colors?.primary.values ?? [],
            homeJersey: team.colors?.homeJersey.values ?? [],
            awayJersey: team.colors?.awayJersey.values ?? []
        )
        return detail
    }

    /// Mints a shareable invite link — the web's `/teams/invite/<token>` page,
    /// which works for anyone the link is sent to.
    public func createInvite() async {
        isCreatingInvite = true
        error = nil
        defer { isCreatingInvite = false }
        do {
            let payload = try await host.client.run(
                CreateTeamInviteMutation(variables: .init(team: EntityRef(id: teamId)))
            ).createTeamInvite
            if let message = payload.errors.combinedMessage {
                error = message
                return
            }
            if let token = payload.teamInvite?.token {
                inviteURL = host.webOrigin.appending(path: "teams/invite/\(token)")
            }
        } catch {
            self.error = error.userFacingMessage
        }
    }
}
