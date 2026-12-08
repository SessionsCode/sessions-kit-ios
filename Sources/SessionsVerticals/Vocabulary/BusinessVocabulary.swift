import Foundation
import SwiftUI

/// The business's domain vocabulary — the nouns the buyer chrome uses where a
/// generic "Session" would read as foreign to the vertical: a yoga studio's
/// classes, a clinic's appointments, a league's games, a theatre's showtimes.
///
/// A port of the web's `resolveBusinessVocabulary`: resolved once per business from
/// its declared `structures` and `activityTypes`, carried in the environment
/// (`\.businessVocabulary`), and worded from this module's `Vocabulary` table,
/// generated from the web's `vocabulary.*` and per-term copy so every client
/// says the same word.
public struct BusinessVocabulary: Sendable, Hashable {
    /// What a single scheduled occurrence is called.
    public enum SessionTerm: String, Sendable, CaseIterable {
        case session, `class`, appointment, game, showtime
    }

    /// Every term id the `Vocabulary` table can word.
    public enum Term: String, Sendable, CaseIterable {
        case session, `class`, appointment, game, showtime
        case staff, instructor, practitioner, coach, performer
        case participant, client, player, ticketHolder
        case activity, production, registration, ticket, spot, seat, person, guest
    }

    public let session: SessionTerm
    public let staff: Term
    public let participant: Term
    public let activity: Term
    public let registration: Term
    public let spot: Term
    public let admission: Term

    /// Sessions / Staff / Participants — the unpersonalized fallback.
    public static let general = BusinessVocabulary(
        session: .session,
        staff: .staff,
        participant: .participant,
        activity: .activity,
        registration: .registration,
        spot: .spot,
        admission: .person
    )

    private init(
        session: SessionTerm,
        staff: Term,
        participant: Term,
        activity: Term,
        registration: Term,
        spot: Term,
        admission: Term
    ) {
        self.session = session
        self.staff = staff
        self.participant = participant
        self.activity = activity
        self.registration = registration
        self.spot = spot
        self.admission = admission
    }

    /// Resolves a whole business's vocabulary from its `Business.structures`
    /// and `Business.activityTypes`. A business mixing structures gets the
    /// generic "Session"; an all-performance business gets showtimes and
    /// tickets.
    public init(structures: [String]?, activityTypes: [String]?) {
        let structures = structures ?? []
        let types = activityTypes ?? []

        let sessionTerms = Set(structures.map { Self.sessionTermByStructure[$0] ?? .session })
        let session: SessionTerm = sessionTerms.count == 1 ? sessionTerms.first! : .session

        if !types.isEmpty, types.allSatisfy(Self.performanceTypes.contains) {
            self.init(
                session: .showtime,
                staff: .performer,
                participant: .ticketHolder,
                activity: .production,
                registration: .ticket,
                spot: .seat,
                admission: .ticket
            )
            return
        }

        let categories = Set(types.map(Self.category))
        let allHealth = categories == [.health]
        let allCoached = !categories.isEmpty && categories.allSatisfy { [.team, .racket, .combat].contains($0) }

        var staff: Term = switch session {
        case .class: .instructor
        case .appointment: .practitioner
        case .game: .coach
        default: .staff
        }
        if allHealth, staff != .coach {
            staff = .practitioner
        } else if allCoached, staff != .staff {
            staff = .coach
        }
        let participant: Term = session == .game ? .player : staff == .practitioner ? .client : .participant

        self.init(
            session: session,
            staff: staff,
            participant: participant,
            activity: session == .class ? .class : .activity,
            registration: .registration,
            spot: .spot,
            // A game takes players. A class admits people, even a coached one
            // (a boxing class is a room of people working out); a coached sport
            // booked any other way (a court, a private lesson) keeps players.
            // A business that runs any classes admits people business-wide.
            // Mirrors the web's `resolveTerms`.
            admission: participant == .player || (allCoached && !sessionTerms.contains(.class)) ? .player : .person
        )
    }

    private static let sessionTermByStructure: [String: SessionTerm] = [
        "class": .class,
        // Drop-in bookings and 1:1 appointments are both appointment-shaped.
        "booking": .appointment,
        "appointment": .appointment,
        "league": .game,
        "session": .session,
        "other": .session,
    ]

    private enum Category { case team, racket, combat, health, other }

    /// The few activity-type categories the resolver reads, from the web's
    /// `ACTIVITY_DEFINITIONS`.
    private static func category(_ type: String) -> Category {
        if teamTypes.contains(type) { return .team }
        if racketTypes.contains(type) { return .racket }
        if combatTypes.contains(type) { return .combat }
        if healthTypes.contains(type) { return .health }
        return .other
    }

    private static let teamTypes: Set<String> = [
        "football.american", "football.australian", "baseball", "basketball", "volleyball.beach", "bowling",
        "cricket", "curling", "handball", "hockey", "lacrosse", "rugby", "soccer", "softball", "ultimate",
        "volleyball", "water_polo",
    ]
    private static let racketTypes: Set<String> = [
        "badminton", "tennis.paddle", "pickleball", "racquetball", "squash", "tennis.table", "tennis",
    ]
    private static let combatTypes: Set<String> = [
        "boxing", "fencing", "judo", "karate", "kickboxing", "martial_arts", "martial_arts.mixed", "wrestling",
    ]
    /// Whether booking an activity of this type is *called* getting tickets
    /// ("Get tickets") — the web's `activitySaysTickets`. Only a performance
    /// sells tickets. An activity with no type keeps the ticket words its
    /// price list earns, as it did before the words followed the vocabulary.
    public static func activitySaysTickets(type: String?) -> Bool {
        guard let type else { return true }
        return performanceTypes.contains(type)
    }

    /// Whether an activity of this type is a performance — a production with
    /// a poster. Unlike ``activitySaysTickets(type:)``, an activity with no
    /// type is not one. The web's `isPerformanceActivityType`.
    public static func activityIsPerformance(type: String?) -> Bool {
        type.map(performanceTypes.contains) ?? false
    }

    private static let healthTypes: Set<String> = [
        "health.physical_therapy", "health.chiropractic", "health.massage", "health.aesthetics",
        "health.acupuncture", "health.nutrition",
    ]
    private static let performanceTypes: Set<String> = [
        "performance.theater", "performance.musical", "performance.opera", "performance.dance",
        "performance.concert", "performance.comedy", "performance.improv", "film.screening", "other.performance",
    ]
}

// MARK: - Wording

public extension BusinessVocabulary.SessionTerm {
    var term: BusinessVocabulary.Term { BusinessVocabulary.Term(rawValue: rawValue)! }
}

public extension BusinessVocabulary {
    /// "Class" / "Classes" — title-cased, for headings and labels.
    static func name(_ term: Term, plural: Bool) -> String {
        Self.string("vocabulary.\(term.rawValue).\(plural ? "other" : "one")")
    }

    /// "class" / "classes" — the same word cased for the middle of a sentence
    /// (the web's `vocabularyTermInSentence`).
    static func inSentence(_ term: Term, plural: Bool) -> String {
        name(term, plural: plural).lowercased(with: .current)
    }

    /// "Classes" — this business's sessions, title-cased.
    var sessionsName: String { Self.name(session.term, plural: true) }

    // MARK: Challenges

    /// "5 classes" — a challenge goal on a home-block card.
    func challengeCount(_ count: Int) -> String { challenge("count", count) }

    /// "2 classes to go", or "2 classes to go · rank 3".
    func challengeToGo(_ count: Int, rank: Int? = nil) -> String {
        if let rank { return challenge("toGoRanked", count, rank) }
        return challenge("toGo", count)
    }

    /// "5 classes to complete".
    func challengeJoinGoal(_ count: Int) -> String { challenge("joinGoal", count) }

    /// "7 classes" — a leaderboard row's tally.
    func challengeLeaderboardCount(_ count: Int) -> String { challenge("leaderboardCount", count) }

    /// "No classes attended — be the first on the board".
    var challengeLeaderboardEmpty: String { Self.string("challenge.\(session.rawValue).leaderboardEmpty") }

    /// "classes" — the caption under the goal stat.
    var challengeStatCaption: String { Self.string("challenge.\(session.rawValue).statCaption") }

    /// "Completed · 5 of 5 classes".
    func challengeSelfCardDetail(completed: Int, goal: Int) -> String {
        challenge("selfCardDetail", completed, goal)
    }

    /// "3 of 10 classes".
    func challengeSelfCardProgress(completed: Int, goal: Int) -> String {
        challenge("selfCardProgress", min(completed, goal), goal)
    }

    /// "You attended all 5 classes in October Streak."
    func challengeCelebrationDetail(challengeName: String, goal: Int) -> String {
        Self.format("challenge.\(session.rawValue).celebrationDetail", challengeName, goal)
    }

    // MARK: Schedule

    /// "No classes on this day".
    var scheduleNoneOnDay: String { Self.format("schedule.noSessionsOnDay", sessionsInSentence) }
    /// "No classes match your filters on this day".
    var scheduleNoMatchOnDay: String { Self.format("schedule.noMatchingOnDay", sessionsInSentence) }
    /// "No classes match your filters this week".
    var scheduleNoMatchThisWeek: String { Self.format("schedule.noMatchingThisWeek", sessionsInSentence) }
    /// "No classes match your filters this month".
    var scheduleNoMatchThisMonth: String { Self.format("schedule.noMatchingThisMonth", sessionsInSentence) }
    /// "New classes will appear here".
    var scheduleEmptyHint: String { Self.format("schedule.emptyHint", sessionsInSentence) }
    /// "No classes match your filters" — a whole list filtered empty. Worded
    /// per term so French and Spanish agree ("Aucun cours", "Aucune séance").
    var scheduleNoMatching: String { Self.string("schedule.\(session.rawValue).noMatching") }
    /// "No upcoming classes".
    var scheduleNoneUpcoming: String { Self.string("schedule.\(session.rawValue).noneUpcoming") }

    // MARK: Account

    /// A performance business, whose buyers hold tickets, not booked
    /// sessions: its home card, schedule filter and booked page say tickets
    /// where a studio's say sessions.
    var saysTickets: Bool { session == .showtime }

    /// The term the buyer's account schedule speaks in — the web's
    /// `BusinessPublicAccountModel` rule: a game is a session there, since its
    /// empty state opens the schedule, not a leagues list.
    var accountTerm: SessionTerm { session == .game ? .session : session }

    /// "No upcoming tickets" — the account schedule with nothing ahead.
    var accountEmptyHeading: String { Self.string("account.\(accountTerm.rawValue).emptyHeading") }
    /// "Tickets you buy will appear here".
    var accountEmptySubheading: String { Self.string("account.\(accountTerm.rawValue).emptySubheading") }
    /// "Get tickets" — the empty state's way to the schedule.
    var accountEmptyAction: String { Self.string("account.\(accountTerm.rawValue).emptyAction") }
    /// "No past tickets" — the account schedule's Past with nothing in it.
    var accountEmptyPastHeading: String { Self.string("account.\(accountTerm.rawValue).emptyPastHeading") }

    // MARK: Products

    /// "10 classes" — a pass's allowance.
    func productSessionCount(_ count: Int) -> String {
        Self.format("products.\(session.rawValue).count", count)
    }

    /// "4 classes per month" — a membership's allowance; `period` is the
    /// already-worded cycle ("month", "2 weeks").
    func productSessionsPerPeriod(_ count: Int, period: String) -> String {
        Self.format("products.\(session.rawValue).perPeriod", count, period)
    }

    /// "Unlimited classes".
    var productUnlimitedSessions: String { Self.string("products.\(session.rawValue).unlimited") }

    /// "$22/class".
    func productPerSessionPrice(_ price: String) -> String {
        Self.format("products.perSessionPrice", price, Self.inSentence(session.term, plural: false))
    }

    private var sessionsInSentence: String { Self.inSentence(session.term, plural: true) }

    private func challenge(_ family: String, _ arguments: any CVarArg...) -> String {
        Self.format("challenge.\(session.rawValue).\(family)", arguments: arguments)
    }

    private static func string(_ key: String) -> String {
        Bundle.module.localizedString(forKey: key, value: nil, table: "Vocabulary")
    }

    private static func format(_ key: String, _ arguments: any CVarArg...) -> String {
        format(key, arguments: arguments)
    }

    /// Keys are chosen at runtime, so they're looked up through the bundle; the
    /// returned format carries the table's plural rules for `String(format:)`.
    private static func format(_ key: String, arguments: [any CVarArg]) -> String {
        String(format: string(key), locale: .current, arguments: arguments)
    }
}

public extension EnvironmentValues {
    /// The current business's vocabulary; `.general` until a business loads.
    @Entry var businessVocabulary: BusinessVocabulary = .general
}
