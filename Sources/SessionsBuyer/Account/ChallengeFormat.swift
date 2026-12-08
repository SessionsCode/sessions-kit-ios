#if canImport(UIKit)
import Foundation

// The challenge page itself is shared with Sessions Go:
// `SessionsVerticals.ChallengeDetailView`, reached by id through
// `VerticalsRoute.challenge(id:name:)` or `AccountRoute.challenge`.

enum ChallengeFormat {
    static func dateRange(_ start: Date, _ end: Date) -> String {
        let formatter = Date.IntervalFormatStyle(date: .abbreviated, time: .omitted)
        return formatter.format(start..<max(start, end))
    }
}
#endif
