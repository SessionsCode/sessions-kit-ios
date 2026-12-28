import Foundation
import SessionsDesignSystem

/// The challenge screens' copy, from this module's own `Challenges` table —
/// the web's `pages.challengeDetails.*` and `pages.businessPublic.celebration.*`
/// strings, read through `L10n` with `table: .challenges`. The copy that names
/// what a challenge counts ("5 classes to go") comes from the business's
/// ``BusinessVocabulary`` instead, as on the web.
extension L10n {
    /// The challenge screens' named copy.
    enum Challenges {
        static var eyebrow: String { L10n.string("challenge.eyebrow", table: .challenges) }
        static var leaderboardHeading: String { L10n.string("challenge.leaderboard.heading", table: .challenges) }
        /// "No classes attended — be the first on the board".
        static func leaderboardEmpty(_ vocabulary: BusinessVocabulary) -> String { vocabulary.challengeLeaderboardEmpty }
        static var anonymousEntrant: String { L10n.string("challenge.leaderboard.anonymous", table: .challenges) }
        static var completedTag: String { L10n.string("challenge.leaderboard.complete", table: .challenges) }
        static var youChip: String { L10n.string("challenge.leaderboard.you", table: .challenges) }

        /// "1 class" / "7 classes" — a board row's count.
        static func leaderboardCount(_ vocabulary: BusinessVocabulary, _ count: Int) -> String {
            vocabulary.challengeLeaderboardCount(count)
        }

        /// "Completed · 5 of 5 classes" — the pinned card once finished.
        static func selfCardDetail(_ vocabulary: BusinessVocabulary, completed: Int, goal: Int) -> String {
            vocabulary.challengeSelfCardDetail(completed: completed, goal: goal)
        }

        /// "3 of 10 classes" — the pinned card while climbing.
        static func selfCardProgress(_ vocabulary: BusinessVocabulary, completed: Int, goal: Int) -> String {
            vocabulary.challengeSelfCardProgress(completed: completed, goal: goal)
        }

        static func rank(_ rank: Int) -> String { L10n.format("challenge.rank", table: .challenges, rank) }

        // MARK: Details

        static var joinTitle: String { L10n.string("challenge.join.title", table: .challenges) }
        static var joinedTitle: String { L10n.string("challenge.joined.title", table: .challenges) }
        static var joinedTitleComplete: String { L10n.string("challenge.joined.titleComplete", table: .challenges) }
        /// "classes" — the caption under the goal stat.
        static func statSessions(_ vocabulary: BusinessVocabulary) -> String { vocabulary.challengeStatCaption }
        static var statParticipants: String { L10n.string("challenge.stat.participants", table: .challenges) }
        static var notFoundHeading: String { L10n.string("challenge.notFound.heading", table: .challenges) }
        static var notFoundText: String { L10n.string("challenge.notFound.text", table: .challenges) }
        static var errorHeading: String { L10n.string("challenge.error.heading", table: .challenges) }
        static var errorDescription: String { L10n.string("challenge.error.description", table: .challenges) }
        static var retry: String { L10n.string("challenge.error.retry", table: .challenges) }

        /// "5 classes to complete" — the join panel's second line.
        static func joinGoal(_ vocabulary: BusinessVocabulary, _ count: Int) -> String {
            vocabulary.challengeJoinGoal(count)
        }

        /// "2 classes to go", or "2 classes to go · rank 3" with a board rank.
        static func toGo(_ vocabulary: BusinessVocabulary, _ count: Int, rank: Int?) -> String {
            vocabulary.challengeToGo(count, rank: rank)
        }

        /// "Finished #2 · Oct 3", "Finished Oct 3", or "Rank 2".
        static func finished(rank: Int?, date: Date?) -> String? {
            let day = date?.formatted(SessionsDateFormat.style().month(.abbreviated).day())
            switch (rank, day) {
            case (let rank?, let day?): return L10n.format("challenge.finished.rankAndDate", table: .challenges, rank, day)
            case (nil, let day?): return L10n.format("challenge.finished.date", table: .challenges, day)
            case (let rank?, nil): return self.rank(rank)
            case (nil, nil): return nil
            }
        }

        /// "October 1, 2026 — October 31, 2026".
        static func dateRange(_ start: Date, _ end: Date) -> String {
            let style = Date.FormatStyle(date: .long, time: .omitted)
            return L10n.format("challenge.dateRange", table: .challenges, start.formatted(style), end.formatted(style))
        }

        // MARK: Leaderboard name

        static var nameHeading: String { L10n.string("challenge.name.heading", table: .challenges) }
        static var nameDescription: String { L10n.string("challenge.name.description", table: .challenges) }
        static var nameCalloutAction: String { L10n.string("challenge.name.callout", table: .challenges) }
        static var nameLabel: String { L10n.string("challenge.name.label", table: .challenges) }
        static var nameHelp: String { L10n.string("challenge.name.help", table: .challenges) }
        static var nameSave: String { L10n.string("challenge.name.save", table: .challenges) }
        static var nameFailed: String { L10n.string("challenge.name.failed", table: .challenges) }
        static var nameCancel: String { L10n.string("challenge.name.cancel", table: .challenges) }

        /// "You're on the leaderboard as RestDayWho" — the toast once a name saves.
        static func nameSaved(_ alias: String) -> String {
            L10n.format("challenge.name.saved %@", table: .challenges, alias)
        }

        // MARK: Celebration

        static func celebrationHeading(won: Bool) -> String {
            L10n.string(forKey: won ? "challenge.celebration.headingFirst" : "challenge.celebration.heading", table: .challenges)
        }

        /// One or two sentences: what they did, then — unless the heading already
        /// claimed first place — where they placed.
        static func celebrationDetail(_ vocabulary: BusinessVocabulary, challengeName: String, goal: Int, rank: Int?) -> String {
            var sentences = [vocabulary.challengeCelebrationDetail(challengeName: challengeName, goal: goal)]
            if let rank, rank != 1 {
                sentences.append(L10n.format("challenge.celebration.rankSentence", table: .challenges, rank))
            }
            return sentences.joined(separator: " ")
        }

        static var celebrationDone: String { L10n.string("challenge.celebration.done", table: .challenges) }
        static var share: String { L10n.string("challenge.share", table: .challenges) }
        static var shareError: String { L10n.string("challenge.share.error", table: .challenges) }

        // MARK: Join sheet

        static var joinAction: String { L10n.string("challenge.join.action", table: .challenges) }
        static var aliasLabel: String { L10n.string("challenge.join.aliasLabel", table: .challenges) }

        /// How the viewer will be listed on the board — the web's
        /// `nameNoteFirst` / `nameNoteFull`. Nil on an alias board: the alias
        /// field's "Anonymous" placeholder says how a blank alias is listed.
        static func nameNote(_ display: String) -> String? {
            switch display {
            case "FULL_NAME": L10n.string("challenge.join.nameNoteFull", table: .challenges)
            case "ALIAS": nil
            default: L10n.string("challenge.join.nameNoteFirst", table: .challenges)
            }
        }

        /// "You joined October Streak".
        static func joined(_ name: String) -> String {
            L10n.format("challenge.join.joined %@", table: .challenges, name)
        }

        // MARK: Attendance calendar

        /// "Your classes" — the business's own word for what was attended.
        static func calendarHeading(_ vocabulary: BusinessVocabulary) -> String {
            L10n.format(
                "challenge.calendar.heading %@",
                table: .challenges,
                BusinessVocabulary.inSentence(vocabulary.session.term, plural: true)
            )
        }

        /// "Attended on 4 days" — counts days; each day's own count is on
        /// its cell.
        static func calendarCaption(days: Int) -> String {
            L10n.string("challenge.calendar.caption \(days)", table: .challenges)
        }

        /// "Tue, Oct 19 — 1 class, today".
        static func calendarToday(_ label: String) -> String {
            L10n.format("challenge.calendar.today %@", table: .challenges, label)
        }

        /// "Tue, Sep 22 — 2 classes" — one attended day's accessible name.
        static func calendarDay(_ vocabulary: BusinessVocabulary, date: String, count: Int) -> String {
            L10n.format("challenge.calendar.day %@ %@", table: .challenges, date, vocabulary.challengeLeaderboardCount(count))
        }
    }
}
