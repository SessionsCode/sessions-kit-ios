import Foundation
import SessionsDesignSystem
import SessionsModels

// MARK: - The table's shape, from `Activity.standingsTable`

/// A column of the standings table, in the server's order
/// (`StandingsColumn`). The table draws exactly the columns the server lists.
public enum StandingsColumn: String, Sendable, Hashable, CaseIterable, Decodable {
    case played, wins, losses, draws, forfeitWins, forfeitLosses, points
    case setsWon, setsLost, setDifference, scoreFor, scoreAgainst, scoreDifference
}

/// What `scoreFor` counts (`StandingsScoreUnit`), for labels and the legend.
public enum StandingsScoreUnit: String, Sendable, Hashable, Decodable {
    case goals, points, runs
}

/// One counted result in a team's last five (`StandingsResult`).
public enum StandingsResult: String, Sendable, Hashable, Decodable {
    case win, loss, draw
}

/// One game in a team's last five (`StandingsFormEntry`), from that team's
/// side: what its form dot summarises and opens.
public struct StandingsFormGame: Sendable, Hashable {
    public let result: StandingsResult
    /// The game's session, for its fixture page; nil for a tournament match
    /// played without one.
    public let sessionId: ID?
    public let opponentId: ID?
    public let opponentName: String?
    public let setsFor: Int
    public let setsAgainst: Int
    public let scoreFor: Int
    public let scoreAgainst: Int
    public let forfeit: Bool
    public let playedAt: Date
    /// Each set's points, this team's side first, in order; empty for a
    /// forfeit or a running-score sport.
    public var sets: [StandingsFormSet] = []
    /// The opponent's badge, for the match card.
    public var opponentMark: TeamMark?

    /// Which side forfeited: the opponent on a win by forfeit, this team on
    /// a loss, both on a double forfeit (read as a tie).
    public var forfeitedByTeam: Bool { forfeit && result != .win }
    public var forfeitedByOpponent: Bool { forfeit && result != .loss }

    public init(
        result: StandingsResult,
        sessionId: ID? = nil,
        opponentId: ID? = nil,
        opponentName: String? = nil,
        setsFor: Int = 0,
        setsAgainst: Int = 0,
        scoreFor: Int = 0,
        scoreAgainst: Int = 0,
        forfeit: Bool = false,
        playedAt: Date,
        sets: [StandingsFormSet] = [],
        opponentMark: TeamMark? = nil
    ) {
        self.sets = sets
        self.opponentMark = opponentMark
        self.result = result
        self.sessionId = sessionId
        self.opponentId = opponentId
        self.opponentName = opponentName
        self.setsFor = setsFor
        self.setsAgainst = setsAgainst
        self.scoreFor = scoreFor
        self.scoreAgainst = scoreAgainst
        self.forfeit = forfeit
        self.playedAt = playedAt
    }
}

/// One set of a recent game (`StandingsFormSet`), this team's side first.
public struct StandingsFormSet: Sendable, Hashable, Decodable {
    public let ours: Int
    public let theirs: Int

    public init(ours: Int, theirs: Int) {
        self.ours = ours
        self.theirs = theirs
    }

    enum CodingKeys: String, CodingKey {
        case ours = "for"
        case theirs = "against"
    }
}

/// What separates teams level on points (`LeagueStandingsTiebreaker`).
public enum StandingsTiebreaker: String, Sendable, Hashable, Decodable {
    case headToHead, wins, setsWon, setDifference, setsLost, scoreDifference, scoreFor, scoreAgainst
}

/// What each result is worth (`LeagueStandingsPoints`).
public struct StandingsPoints: Sendable, Hashable, Decodable {
    public let win: Int
    public let draw: Int
    public let loss: Int
    public let forfeitWin: Int
    public let forfeitLoss: Int

    public init(win: Int, draw: Int, loss: Int, forfeitWin: Int, forfeitLoss: Int) {
        self.win = win
        self.draw = draw
        self.loss = loss
        self.forfeitWin = forfeitWin
        self.forfeitLoss = forfeitLoss
    }
}

/// How a league's table is drawn and ranked (`LeagueStandingsTable`): the
/// columns, what results are worth, and the tiebreak order. The table and
/// its legend both come from this, so they never disagree.
public struct StandingsTableShape: Sendable, Hashable {
    /// What each result is worth; nil when the server sent no rules, and
    /// then the page draws no legend.
    public let points: StandingsPoints?
    public let tiebreakers: [StandingsTiebreaker]
    /// The league set its own rules; false means its sport's defaults.
    public let custom: Bool
    public let columns: [StandingsColumn]
    public let scoreUnit: StandingsScoreUnit

    /// The server sent rules: the page can explain them in a legend.
    public var hasRules: Bool { points != nil }

    public init(
        points: StandingsPoints?,
        tiebreakers: [StandingsTiebreaker],
        custom: Bool = false,
        columns: [StandingsColumn],
        scoreUnit: StandingsScoreUnit
    ) {
        self.points = points
        self.tiebreakers = tiebreakers
        self.custom = custom
        self.columns = columns
        self.scoreUnit = scoreUnit
    }

    /// The shape when `standingsTable` is null — an older server that
    /// doesn't send it, or a league whose `leagues` feature is off: the
    /// columns the table always had, and no rules, so no legend.
    public static let fallback = StandingsTableShape(
        points: nil,
        tiebreakers: [],
        columns: [.played, .wins, .losses],
        scoreUnit: .points
    )
}

/// The wire shape of `standingsTable { … }`. Enum values this build doesn't
/// know are dropped rather than failing the whole page.
struct StandingsTableData: Decodable, Sendable {
    struct Rules: Decodable, Sendable {
        let points: StandingsPoints
        let tiebreakers: [String]
        let custom: Bool
    }

    let rules: Rules
    let columns: [String]
    let scoreUnit: String

    var shape: StandingsTableShape {
        StandingsTableShape(
            points: rules.points,
            tiebreakers: rules.tiebreakers.compactMap(StandingsTiebreaker.init(rawValue:)),
            custom: rules.custom,
            columns: columns.compactMap(StandingsColumn.init(rawValue:)),
            scoreUnit: StandingsScoreUnit(rawValue: scoreUnit) ?? .points
        )
    }
}

/// The wire shape of one `StandingsEntry`, shared by the league and team
/// queries.
struct StandingsEntryData: Decodable, Sendable {
    struct TeamRef: Decodable, Sendable {
        struct Abbreviation: Decodable, Sendable { let display: String }
        struct Colors: Decodable, Sendable {
            struct ColorSet: Decodable, Sendable {
                let values: [String]
                let primary: String?
                let on: String?
                let textColors: [String]?
            }

            let primary: ColorSet
        }

        let id: ID
        let name: String
        let abbreviation: Abbreviation?
        let colors: Colors?

        /// The badge the match rows draw: abbreviation on the team's colours.
        var mark: TeamMark {
            TeamMark(
                name: name,
                abbreviation: abbreviation?.display,
                colors: colors.map { $0.primary.values.isEmpty ? [$0.primary.primary].compactMap { $0 } : $0.primary.values } ?? [],
                textColors: colors?.primary.textColors ?? [],
                ink: colors?.primary.on
            )
        }
    }

    struct FormEntry: Decodable, Sendable {
        let result: String
        let sessionId: ID?
        let opponent: TeamRef?
        let sets: [StandingsFormSet]?
        let setsFor: Int
        let setsAgainst: Int
        let scoreFor: Int
        let scoreAgainst: Int
        let forfeit: Bool
        let playedAt: DateTime

        var game: StandingsFormGame? {
            StandingsResult(rawValue: result).map {
                StandingsFormGame(
                    result: $0,
                    sessionId: sessionId,
                    opponentId: opponent?.id,
                    opponentName: opponent?.name,
                    setsFor: setsFor,
                    setsAgainst: setsAgainst,
                    scoreFor: scoreFor,
                    scoreAgainst: scoreAgainst,
                    forfeit: forfeit,
                    playedAt: playedAt.date,
                    sets: sets ?? [],
                    opponentMark: opponent?.mark
                )
            }
        }
    }

    let team: TeamRef
    let rank: Int
    let wins: Int
    let losses: Int
    let draws: Int
    let played: Int
    let forfeitWins: Int
    let forfeitLosses: Int
    let points: Int
    let setsWon: Int
    let setsLost: Int
    let scoreFor: Int
    let scoreAgainst: Int
    let form: [FormEntry]

    var standing: LeagueDivision.Standing {
        LeagueDivision.Standing(
            teamId: team.id,
            teamName: team.name,
            mark: team.mark,
            rank: rank,
            wins: wins,
            losses: losses,
            draws: draws,
            played: played,
            forfeitWins: forfeitWins,
            forfeitLosses: forfeitLosses,
            points: points,
            setsWon: setsWon,
            setsLost: setsLost,
            scoreFor: scoreFor,
            scoreAgainst: scoreAgainst,
            form: form.compactMap(\.game)
        )
    }
}

/// The `StandingsEntry` selection both the league and team queries make.
let standingsEntrySelection = """
standings {
  team { id name abbreviation { display } colors { primary { values primary on textColors } } }
  rank wins losses draws played forfeitWins forfeitLosses points
  setsWon setsLost scoreFor scoreAgainst
  form {
    result sessionId
    opponent { id name abbreviation { display } colors { primary { values primary on textColors } } }
    setsFor setsAgainst scoreFor scoreAgainst forfeit playedAt
    sets { for against }
  }
}
"""

/// The `Activity.standingsTable` selection.
let standingsTableSelection = """
standingsTable {
  rules { points { win draw loss forfeitWin forfeitLoss } tiebreakers custom }
  columns scoreUnit
}
"""

// MARK: - Formatting and selection

/// The standings' words and numbers, kept out of the views so every rule in
/// the shared spec (labels per score unit, signed differences with a real
/// minus, the points lines' plurals, the teaser's rows) is unit-tested.
public enum StandingsFormat {
    /// U+2212, the typographic minus every negative number uses.
    public static let minus = "\u{2212}"

    /// "−2" for a negative, "3" otherwise.
    public static func number(_ value: Int) -> String {
        value < 0 ? "\(minus)\(-value)" : "\(value)"
    }

    /// "+3", "0", "−2": a difference always shows its sign.
    public static func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : number(value)
    }

    /// The localization key stem of a column: score columns depend on what
    /// the sport scores.
    static func columnKey(_ column: StandingsColumn, unit: StandingsScoreUnit) -> String {
        switch column {
        case .scoreFor, .scoreAgainst, .scoreDifference:
            return "league.standings.column.\(column.rawValue).\(unit.rawValue)"
        default:
            return "league.standings.column.\(column.rawValue)"
        }
    }

    /// The header: "W", "PTS", "+/-", "GF".
    public static func abbreviation(_ column: StandingsColumn, unit: StandingsScoreUnit) -> String {
        L10n.string(forKey: columnKey(column, unit: unit) + ".abbr")
    }

    /// The legend's name: "Wins", "Ranking points", "Goals for".
    public static func name(_ column: StandingsColumn, unit: StandingsScoreUnit) -> String {
        L10n.string(forKey: columnKey(column, unit: unit) + ".name")
    }

    /// The "#" header and its spoken name, "Place".
    public static var rankAbbreviation: String { L10n.string("league.standings.column.rank.abbr") }
    public static var rankName: String { L10n.string("league.standings.column.rank.name") }

    /// The Form column's header and legend name.
    public static var formAbbreviation: String { L10n.string("league.standings.column.form.abbr") }
    public static var formName: String { L10n.string("league.standings.column.form.name") }

    /// The value a row shows in `column`; differences are signed.
    public static func cell(_ column: StandingsColumn, _ standing: LeagueDivision.Standing) -> String {
        switch column {
        case .setDifference, .scoreDifference:
            return signed(standing.value(for: column))
        default:
            return number(standing.value(for: column))
        }
    }

    /// "W" / "L" / "T" inside a form dot.
    public static func formLetter(_ result: StandingsResult) -> String {
        L10n.string(forKey: "league.standings.form.\(result.rawValue)")
    }

    /// "Won" / "Lost" / "Tied" for VoiceOver.
    public static func formLabel(_ result: StandingsResult) -> String {
        L10n.string(forKey: "league.standings.form.\(result.rawValue).label")
    }

    /// The team cell's spoken name: "Place 4, The Digletts".
    public static func placeLabel(rank: Int, team: String) -> String {
        "\(rankName) \(number(rank)), \(team)"
    }

    /// One table row, read as a single VoiceOver element: "Place 4, The
    /// Digletts, 1 win, 1 loss, 1 ranking point, your team" — the shown
    /// columns spoken with the language's plurals, never column by column.
    public static func rowAccessibilityLabel(
        _ standing: LeagueDivision.Standing,
        columns: [StandingsColumn],
        unit: StandingsScoreUnit,
        isViewers: Bool,
        locale: Locale = .current
    ) -> String {
        rowAccessibilityLabel(standing, columns: columns, unit: unit, isViewers: isViewers, bundle: .module, locale: locale)
    }

    static func rowAccessibilityLabel(
        _ standing: LeagueDivision.Standing,
        columns: [StandingsColumn],
        unit: StandingsScoreUnit,
        isViewers: Bool,
        bundle: Bundle,
        locale: Locale
    ) -> String {
        var parts = [
            "\(bundle.localizedString(forKey: "league.standings.column.rank.name", value: nil, table: "Localizable")) \(number(standing.rank))",
            standing.teamName,
        ]
        parts += columns.map { spoken($0, standing, unit: unit, bundle: bundle, locale: locale) }
        if isViewers {
            parts.append(bundle.localizedString(forKey: "league.standings.yourTeam", value: nil, table: "Localizable"))
        }
        return parts.joined(separator: ", ")
    }

    /// "1 win", "4 losses", "+3 set difference": a column's value spoken with
    /// the catalog's plural rules (by the number), shown with a real minus.
    static func spoken(
        _ column: StandingsColumn,
        _ standing: LeagueDivision.Standing,
        unit: StandingsScoreUnit,
        bundle: Bundle = .module,
        locale: Locale = .current
    ) -> String {
        let stem = columnKey(column, unit: unit).replacingOccurrences(of: ".column.", with: ".spoken.")
        let format = bundle.localizedString(forKey: "\(stem) %lld %@", value: nil, table: "Localizable")
        let value = standing.value(for: column)
        return String(format: format, locale: locale, value, cell(column, standing))
    }

    /// A form dot's two summary lines: "Won 2–1" (sets when the table shows
    /// set columns, else the score) or "Won by forfeit", then
    /// "vs Calm Yo Tips · Oct 8".
    public static func formSummary(
        _ game: StandingsFormGame,
        shape: StandingsTableShape,
        locale: Locale = SessionsDateFormat.locale,
        timeZone: TimeZone = .current
    ) -> (headline: String, detail: String) {
        formSummary(game, shape: shape, bundle: .module, locale: locale, timeZone: timeZone)
    }

    static func formSummary(
        _ game: StandingsFormGame,
        shape: StandingsTableShape,
        bundle: Bundle,
        locale: Locale,
        timeZone: TimeZone
    ) -> (headline: String, detail: String) {
        func string(_ key: String) -> String {
            String(localized: String.LocalizationValue(key), table: "Localizable", bundle: bundle, locale: locale)
        }
        let headline: String
        if game.forfeit, game.result != .draw {
            headline = string("league.standings.form.forfeit.\(game.result.rawValue)")
        } else {
            let word = string("league.standings.form.\(game.result.rawValue).label")
            let sets = shape.columns.contains { [.setsWon, .setsLost, .setDifference].contains($0) }
            let (ours, theirs) = sets ? (game.setsFor, game.setsAgainst) : (game.scoreFor, game.scoreAgainst)
            headline = "\(word) \(number(ours))\u{2013}\(number(theirs))"
        }
        var style = SessionsDateFormat.style().month(.abbreviated).day()
        style.locale = locale
        style.timeZone = timeZone
        let date = game.playedAt.formatted(style)
        let detail = game.opponentName.map {
            String(format: string("league.standings.form.versus"), locale: locale, $0, date)
        } ?? date
        return (headline, detail)
    }

    /// The match card a form dot opens: its result, its date, and each
    /// side's sets (or score) as the card draws them.
    public struct MatchCard: Sendable, Hashable {
        public struct Side: Sendable, Hashable {
            public let name: String
            public let mark: TeamMark
            /// This side's points in each set; empty for a running score or
            /// a forfeit.
            public let sets: [Int]
            /// Which of `sets` this side took, for the chips' bold.
            public let wonSets: [Bool]
            /// Sets taken, or the score; nil for a forfeit.
            public let total: Int?
            public let won: Bool
            public let forfeited: Bool
        }

        public let result: StandingsResult
        public let headline: String
        public let date: String
        public let team: Side
        public let opponent: Side
    }

    /// The card's contents for `game`, as played by `team`.
    public static func matchCard(
        _ game: StandingsFormGame,
        team: (name: String, mark: TeamMark),
        shape: StandingsTableShape,
        locale: Locale = SessionsDateFormat.locale,
        timeZone: TimeZone = .current
    ) -> MatchCard {
        let headline: String
        if game.forfeit, game.result != .draw {
            headline = L10n.string(forKey: "league.standings.form.forfeit.\(game.result.rawValue)")
        } else {
            headline = formLabel(game.result)
        }
        var style = SessionsDateFormat.style().month(.abbreviated).day()
        style.locale = locale
        style.timeZone = timeZone
        let usesSets = shape.columns.contains { [.setsWon, .setsLost, .setDifference].contains($0) }
        let sets = game.forfeit || !usesSets ? [] : game.sets
        let ours = sets.map(\.ours)
        let theirs = sets.map(\.theirs)
        let oursTotal = game.forfeit ? nil : (usesSets ? game.setsFor : game.scoreFor)
        let theirsTotal = game.forfeit ? nil : (usesSets ? game.setsAgainst : game.scoreAgainst)
        let opponentName = game.opponentName ?? ""
        return MatchCard(
            result: game.result,
            headline: headline,
            date: game.playedAt.formatted(style),
            team: MatchCard.Side(
                name: team.name,
                mark: team.mark,
                sets: ours,
                wonSets: sets.map { $0.ours > $0.theirs },
                total: oursTotal,
                won: game.result == .win,
                forfeited: game.forfeitedByTeam
            ),
            opponent: MatchCard.Side(
                name: opponentName,
                mark: game.opponentMark ?? TeamMark(name: opponentName, abbreviation: nil),
                sets: theirs,
                wonSets: sets.map { $0.theirs > $0.ours },
                total: theirsTotal,
                won: game.result == .loss,
                forfeited: game.forfeitedByOpponent
            )
        )
    }

    /// The dot's spoken summary: both lines.
    public static func formAccessibilityLabel(_ game: StandingsFormGame, shape: StandingsTableShape) -> String {
        let summary = formSummary(game, shape: shape)
        return "\(summary.headline), \(summary.detail)"
    }

    /// "Open game" is offered only for a game the viewer's team played — the
    /// row's team or its opponent is theirs — and that has a page.
    public static func canOpenGame(_ game: StandingsFormGame, rowTeamId: ID, viewerTeamIds: Set<ID>) -> Bool {
        guard game.sessionId != nil else { return false }
        if viewerTeamIds.contains(rowTeamId) { return true }
        return game.opponentId.map(viewerTeamIds.contains) ?? false
    }

    /// One "What the columns mean" line per shown column, then Form when the
    /// full table draws it: "W — Wins".
    public static func columnLegend(_ shape: StandingsTableShape, includingForm: Bool = true) -> [String] {
        var lines = shape.columns.map { "\(abbreviation($0, unit: shape.scoreUnit)) — \(name($0, unit: shape.scoreUnit))" }
        if includingForm { lines.append("\(formAbbreviation) — \(formName)") }
        return lines
    }

    /// "+2", "0", "−1": a points tile's value.
    public static func pointsValue(_ value: Int) -> String { signed(value) }

    /// A points tile's label: "Win", "Tie", "Loss", "Opponent forfeits",
    /// "Forfeit".
    public static func pointsLabel(_ result: PointsResult) -> String {
        L10n.string(forKey: "league.standings.legend.result.\(result.rawValue)")
    }

    /// Each "How points work" tile: its result and what it is worth.
    public static func pointsTiles(_ shape: StandingsTableShape) -> [(result: PointsResult, value: Int)] {
        guard let points = shape.points else { return [] }
        return pointsResults(shape).map { result in
            let value = switch result {
            case .win: points.win
            case .draw: points.draw
            case .loss: points.loss
            case .forfeitWin: points.forfeitWin
            case .forfeitLoss: points.forfeitLoss
            }
            return (result, value)
        }
    }

    /// A "Breaking ties" step: its title and one help line, per score unit
    /// for the score ones.
    public static func tiebreakStep(
        _ tiebreaker: StandingsTiebreaker,
        unit: StandingsScoreUnit
    ) -> (title: String, help: String) {
        let stem: String = switch tiebreaker {
        case .scoreDifference, .scoreFor, .scoreAgainst:
            "league.standings.tiebreak.step.\(tiebreaker.rawValue).\(unit.rawValue)"
        default:
            "league.standings.tiebreak.step.\(tiebreaker.rawValue)"
        }
        return (L10n.string(forKey: stem + ".title"), L10n.string(forKey: stem + ".help"))
    }

    public static var tiebreakStillLevel: String { L10n.string("league.standings.tiebreak.stillLevel") }

    /// A result the points legend explains, in its reading order.
    public enum PointsResult: String, Sendable, CaseIterable {
        case win, draw, loss, forfeitWin, forfeitLoss
    }

    /// Which results "How points work" explains: win, a tie only when the
    /// table shows ties, loss, and the forfeit lines only when it shows a
    /// forfeit column.
    public static func pointsResults(_ shape: StandingsTableShape) -> [PointsResult] {
        let forfeits = shape.columns.contains(.forfeitWins) || shape.columns.contains(.forfeitLosses)
        var results: [PointsResult] = [.win]
        if shape.columns.contains(.draws) { results.append(.draw) }
        results.append(.loss)
        if forfeits { results += [.forfeitWin, .forfeitLoss] }
        return results
    }

    /// "3 points for a win", "1 point for a tie", "−1 point for forfeiting":
    /// the catalog's plural rules pick the noun from `value` (French says
    /// "0 point"), and the number shows with a real minus.
    public static func pointsLine(_ result: PointsResult, value: Int) -> String {
        pointsLine(result, value: value, bundle: .module, locale: .current)
    }

    /// This module's resources, for a test that reads another language.
    static var resources: Bundle { .module }

    /// `bundle` and `locale` let a test read another language's table and
    /// plural rules.
    static func pointsLine(_ result: PointsResult, value: Int, bundle: Bundle, locale: Locale) -> String {
        let shown = number(value)
        let key: String.LocalizationValue = switch result {
        case .win: "league.standings.points.win \(value) \(shown)"
        case .draw: "league.standings.points.draw \(value) \(shown)"
        case .loss: "league.standings.points.loss \(value) \(shown)"
        case .forfeitWin: "league.standings.points.forfeitWin \(value) \(shown)"
        case .forfeitLoss: "league.standings.points.forfeitLoss \(value) \(shown)"
        }
        return String(localized: key, table: "Localizable", bundle: bundle, locale: locale)
    }

    /// Every "How points work" line for `shape`.
    public static func pointsLines(_ shape: StandingsTableShape) -> [String] {
        guard let points = shape.points else { return [] }
        return pointsResults(shape).map { result in
            let value = switch result {
            case .win: points.win
            case .draw: points.draw
            case .loss: points.loss
            case .forfeitWin: points.forfeitWin
            case .forfeitLoss: points.forfeitLoss
            }
            return pointsLine(result, value: value)
        }
    }

    /// "Most wins", "Best goal difference" — the score ones per unit.
    public static func tiebreaker(_ tiebreaker: StandingsTiebreaker, unit: StandingsScoreUnit) -> String {
        switch tiebreaker {
        case .scoreDifference, .scoreFor, .scoreAgainst:
            return L10n.string(forKey: "league.standings.tiebreak.\(tiebreaker.rawValue).\(unit.rawValue)")
        default:
            return L10n.string(forKey: "league.standings.tiebreak.\(tiebreaker.rawValue)")
        }
    }

    public static var tiebreakIntro: String { L10n.string("league.standings.tiebreak.intro") }
    public static var tiebreakOutro: String { L10n.string("league.standings.tiebreak.outro") }

    /// The overview teaser's columns: W, L, T only when the table shows
    /// ties, then PTS.
    public static func teaserColumns(_ shape: StandingsTableShape) -> [StandingsColumn] {
        shape.columns.contains(.draws) ? [.wins, .losses, .draws, .points] : [.wins, .losses, .points]
    }

    /// Rows a teaser shows: the first `limit` as the server ranked them, then
    /// the viewer's own row(s) when they sit lower.
    public static func teaserRows(
        _ standings: [LeagueDivision.Standing],
        viewerTeamIds: Set<ID>,
        limit: Int = 5
    ) -> [LeagueDivision.Standing] {
        let top = Array(standings.prefix(limit))
        let below = standings.dropFirst(limit).filter { viewerTeamIds.contains($0.teamId) }
        return top + below
    }

    /// A teaser line: a ranked row, or the "…" gap before the viewer's own
    /// row when it sits below the top rows.
    public enum TeaserItem: Hashable, Identifiable {
        case row(LeagueDivision.Standing)
        case gap(before: ID)

        public var id: String {
            switch self {
            case .row(let standing): "row-\(standing.teamId.rawValue)"
            case .gap(let before): "gap-\(before.rawValue)"
            }
        }
    }

    /// The teaser's lines: the top `limit`, then each of the viewer's rows
    /// below them, with a gap wherever rows are skipped.
    public static func teaserItems(
        _ standings: [LeagueDivision.Standing],
        viewerTeamIds: Set<ID>,
        limit: Int = 5
    ) -> [TeaserItem] {
        var items: [TeaserItem] = []
        var last = -1
        for (index, standing) in standings.enumerated()
        where index < limit || viewerTeamIds.contains(standing.teamId) {
            if index > last + 1 { items.append(.gap(before: standing.teamId)) }
            items.append(.row(standing))
            last = index
        }
        return items
    }

    /// The teaser's division: the viewer's own, else the first.
    public static func teaserDivision(
        _ divisions: [LeagueDivision],
        viewerTeamIds: Set<ID>
    ) -> LeagueDivision? {
        divisions.first { division in
            !division.teamIds.isDisjoint(with: viewerTeamIds)
                || division.standings.contains { viewerTeamIds.contains($0.teamId) }
        } ?? divisions.first
    }
}
