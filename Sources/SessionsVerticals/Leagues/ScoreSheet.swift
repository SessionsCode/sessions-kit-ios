import Foundation
import SessionsModels

/// How a fixture's score sheet adds up — the one thing that differs between
/// scoring families. A port of the web's `leagueScoreSheetShape` /
/// `leagueScoreRowCount` and `createMatchScoreEntry`, so a captain's report from the
/// app and from the web agree on who won.
public enum ScoreSheetShape: Sendable, Hashable {
    /// Each row is a set; the match goes to whoever took more of them.
    case sets
    /// Each row is a period; the match goes to whoever scored more points
    /// across all of them.
    case total
    /// One row, and it is the whole result.
    case single
}

public struct ScoreSheetRules: Sendable, Hashable {
    public let scoringFamily: String?
    public let winAt: Int?
    public let setCap: Int?
    public let periodCount: Int?
    public let periodKind: String?
    /// Every one of `setCap` sets is played whatever the score
    /// (`LeagueRules.fixedSetCount`).
    public let fixedSetCount: Bool?

    public init(
        scoringFamily: String?, winAt: Int?, setCap: Int?, periodCount: Int?, periodKind: String?,
        fixedSetCount: Bool? = nil
    ) {
        self.scoringFamily = scoringFamily
        self.winAt = winAt
        self.setCap = setCap
        self.periodCount = periodCount
        self.periodKind = periodKind
        self.fixedSetCount = fixedSetCount
    }

    /// Played out, level on sets is a result — a draw. The web's
    /// `playsFixedSetCount`.
    public var allowsDraw: Bool { fixedSetCount == true && (setCap ?? 0) > 1 && shape == .sets }

    /// An activity with no sport is scored as an open running score (`goals`
    /// with no periods), which is `GENERIC_DEFAULT_RULES` on the server.
    private var family: String { scoringFamily ?? "goals" }

    public var shape: ScoreSheetShape {
        switch family {
        case "raceToPoints": return .single
        case "goals": return (periodCount ?? 0) > 1 ? .total : .single
        default: return (setCap ?? 0) == 1 ? .single : .sets
        }
    }

    /// How many rows the sheet opens with.
    public var rowCount: Int {
        switch family {
        case "goals": return max(periodCount ?? 1, 1)
        case "raceToPoints": return 1
        default:
            if let setCap, setCap > 0 { return setCap }
            let winAt = winAt ?? 0
            return winAt > 0 ? winAt * 2 - 1 : 1
        }
    }
}

/// The rows a captain types into, and the `reportMatchScore` payload they make.
public struct ScoreSheet: Sendable, Hashable {
    public struct Row: Sendable, Hashable {
        public var home: String
        public var away: String

        public init(home: String = "", away: String = "") {
            self.home = home
            self.away = away
        }
    }

    public enum Side: String, Sendable {
        /// The home competitor. `MatchTeam` calls it `us`.
        case home = "us"
        /// The away competitor, `them`.
        case away = "them"
    }

    public let shape: ScoreSheetShape
    /// A set apiece is a draw rather than a score still to decide
    /// (``ScoreSheetRules/allowsDraw``).
    public let allowsDraw: Bool
    /// The sets a draw needs entered — every one of the format's.
    private let drawSetCount: Int
    public var rows: [Row]
    /// What the sheet was seeded with — the result already on the board, for
    /// a captain correcting it in a dispute. Empty for a blank sheet.
    public let initial: [Row]

    public init(rules: ScoreSheetRules) {
        shape = rules.shape
        allowsDraw = rules.allowsDraw
        drawSetCount = rules.rowCount
        rows = Array(repeating: Row(), count: shape == .single ? 1 : rules.rowCount)
        initial = []
    }

    /// A sheet prefilled with a recorded result — the web's
    /// `createMatchScoreEntry(…, initialSets)`. A result with no rows (a
    /// forfeit) opens blank at the league's length, so "we did play it, and
    /// here's the score" is still a way to contest a default.
    public init(rules: ScoreSheetRules, recorded: [(home: Int, away: Int)]) {
        shape = rules.shape
        allowsDraw = rules.allowsDraw
        drawSetCount = rules.rowCount
        let seeded = recorded.map { Row(home: String($0.home), away: String($0.away)) }
        rows = seeded.isEmpty
            ? Array(repeating: Row(), count: shape == .single ? 1 : rules.rowCount)
            : seeded
        initial = seeded
    }

    /// Whether the rows differ from what the sheet was seeded with — the
    /// web entry's `dirty`. A blank sheet is dirty once anything is typed.
    public var isDirty: Bool {
        if initial.isEmpty { return rows.contains { !$0.home.isEmpty || !$0.away.isEmpty } }
        return rows != initial
    }

    /// The recorded value of a cell that has been changed — the old number
    /// the dispute grid shows struck through under the new one — or nil when
    /// the cell is unchanged or the sheet was not seeded. A row past the end
    /// of the seed is new, so its recorded value is a dash.
    public func recorded(row index: Int, side: Side) -> String? {
        guard !initial.isEmpty, rows.indices.contains(index) else { return nil }
        let was = initial.indices.contains(index)
            ? (side == .home ? initial[index].home : initial[index].away)
            : ""
        let now = side == .home ? rows[index].home : rows[index].away
        return was == now ? nil : (was.isEmpty ? "–" : was)
    }

    /// Whether the captain may add or remove rows — only a series of sets
    /// has a variable length.
    public var canChangeRowCount: Bool { shape == .sets }

    public mutating func update(row index: Int, side: Side, value: String) {
        guard rows.indices.contains(index) else { return }
        let digits = value.filter(\.isNumber)
        switch side {
        case .home: rows[index].home = digits
        case .away: rows[index].away = digits
        }
    }

    public mutating func addRow() {
        guard canChangeRowCount else { return }
        rows.append(Row())
    }

    public mutating func removeRow(at index: Int) {
        guard canChangeRowCount, rows.count > 1, rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    private struct Scored {
        let home: Int
        let away: Int
        var winner: Side? { home > away ? .home : away > home ? .away : nil }
    }

    private var scored: [Scored] {
        rows.compactMap { row in
            guard let home = Int(row.home), let away = Int(row.away) else { return nil }
            return Scored(home: home, away: away)
        }
    }

    /// Per-side tally: sets won for a series, points for everything else.
    public var totals: (home: Int, away: Int) {
        scored.reduce(into: (home: 0, away: 0)) { result, row in
            if shape == .sets {
                if row.winner == .home { result.home += 1 }
                if row.winner == .away { result.away += 1 }
            } else {
                result.home += row.home
                result.away += row.away
            }
        }
    }

    public var winner: Side? {
        let totals = totals
        return totals.home > totals.away ? .home : totals.away > totals.home ? .away : nil
    }

    /// The result to send, or nil while the entered scores don't decide a
    /// match. A tied set decides nothing and is dropped from a series; a level
    /// running score has no winner to record, so it can't be saved. Played out
    /// (``allowsDraw``), level on sets is a draw: a nil winner.
    func payload(at date: Date = Date()) -> (winner: Side?, sets: [MatchSetInput])? {
        let winner = winner
        let playable = scored.filter { shape != .sets || $0.winner != nil }
        guard !playable.isEmpty else { return nil }
        // A draw needs every set in: 1–1 of a four-set night is half a match.
        if winner == nil && !(allowsDraw && playable.count >= drawSetCount) { return nil }
        let startedAt = DateTime(date)
        return (
            winner,
            playable.map { row in
                MatchSetInput(
                    startedAt: startedAt,
                    winner: row.winner?.rawValue,
                    games: [
                        MatchSetInput.Game(
                            startedAt: startedAt,
                            scoreUs: row.home,
                            scoreThem: row.away,
                            winner: row.winner?.rawValue
                        ),
                    ]
                )
            }
        )
    }

    public var isReady: Bool { payload() != nil }
}
