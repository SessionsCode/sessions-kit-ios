import Foundation

/// What a league fixture's own name says about it: the round it belongs to
/// ("Week 6") and the court it is played on ("Double Gym B").
///
/// A league mirrored from another platform (the league sync) names each
/// fixture `round · court` — "Week 6 · Double Gym B" — because Sessions has
/// no round field and the mirror makes no facility per court. The league
/// screens read the name back so a schedule can group by week and a match
/// row can say which court, the way the league's own site does.
///
/// The rule, shared with the web and Android (`LeagueFixtureLabel.kt`) so all three read a name the same
/// way:
///
/// - `"<round> · <court>"`: the first segment is the round, the rest (joined
///   back with the separator) the court.
/// - A name with no separator is a round only when it is a word and a number
///   ("Week 6", "Semaine 4", "Round 12") — "Final" or "Gym A" alone is not
///   enough to tell a round from a court, so it is neither.
/// - Anything else, an empty name included, says nothing.
public struct LeagueFixtureLabel: Sendable, Hashable {
    /// "Week 6": the round the fixture belongs to, or nil.
    public let round: String?
    /// "Double Gym B": the court within the venue, or nil.
    public let court: String?

    public init(round: String? = nil, court: String? = nil) {
        self.round = round
        self.court = court
    }

    /// The separator the league sync writes between a round and its court.
    public static let separator = " · "

    public init(name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            self.init()
            return
        }
        guard let range = trimmed.range(of: Self.separator) else {
            self.init(round: Self.isNumberedRound(trimmed) ? trimmed : nil)
            return
        }
        let round = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let court = trimmed[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(round: round.isEmpty ? nil : round, court: court.isEmpty ? nil : court)
    }

    /// Where a fixture is played, as one line: "Lycée Claudel · Double Gym B"
    /// — its venue, and the court its name carries. Either part may be
    /// missing; nil when both are.
    public static func `where`(venue: String?, name: String?) -> String? {
        let venue = venue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = [venue, LeagueFixtureLabel(name: name).court].compactMap { part -> String? in
            guard let part, !part.isEmpty else { return nil }
            return part
        }
        // A no-break space before the dot: a wrapped line never ends on "·".
        return parts.isEmpty ? nil : parts.joined(separator: "\u{00A0}· ")
    }

    /// `^\p{L}[\p{L}.]* +[0-9]+$` (ASCII digits and spaces, as the web and Android match them): a word (letters, then letters or dots), some
    /// space, then a number.
    private static func isNumberedRound(_ value: String) -> Bool {
        value.range(of: #"^\p{L}[\p{L}.]* +[0-9]+$"#, options: .regularExpression) != nil
    }
}
