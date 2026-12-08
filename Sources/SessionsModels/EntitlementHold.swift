import Foundation

/// A membership's hold, as every app reads it: `Entitlement.hold { from until }`
/// (both public, so the buyer apps see them too). Set only while a hold is
/// running or still to come.
public struct EntitlementHoldPeriod: Decodable, Sendable, Hashable {
    /// The first moment it is on hold.
    public let from: DateTime
    /// The first moment it pays again — exclusive, so the last day on hold is
    /// the day before. Nil for an open-ended hold mirrored from the platform a
    /// studio is moving off.
    public let until: DateTime?

    public init(from: DateTime, until: DateTime?) {
        self.from = from
        self.until = until
    }

    /// Where the hold stands, for the line that replaces "Renews …".
    public enum State: Equatable, Sendable {
        /// On hold now; `lastDay` is the last day it can't be booked with.
        case running(lastDay: Date)
        /// Starts later.
        case scheduled(from: Date, lastDay: Date)
        /// No end date: lasts until the old platform lifts it.
        case openEnded
    }

    public func state(now: Date = .now) -> State {
        guard let until else { return .openEnded }
        let lastDay = Self.lastDay(until: until.date)
        return now < from.date ? .scheduled(from: from.date, lastDay: lastDay) : .running(lastDay: lastDay)
    }

    /// Whether it has started (an open-ended one counts from its `from`).
    public func isRunning(now: Date = .now) -> Bool { !(now < from.date) }

    /// `until` is exclusive: a moment before it falls on the last day on hold.
    public static func lastDay(until: Date) -> Date { until.addingTimeInterval(-1) }

    /// The start of `day` in `calendar`'s time zone — what a hold's `from` is.
    public static func start(of day: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: day)
    }

    /// The exclusive end the server takes for a hold whose last day is
    /// `lastDay`: the start of the following day in `calendar`'s time zone.
    public static func exclusiveUntil(lastDay: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: lastDay)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }

    /// Whole days from the first day to the last, both included; nil when the
    /// last day comes before the first.
    public static func days(firstDay: Date, lastDay: Date, calendar: Calendar) -> Int? {
        let first = calendar.startOfDay(for: firstDay)
        let last = calendar.startOfDay(for: lastDay)
        guard let between = calendar.dateComponents([.day], from: first, to: last).day else { return nil }
        let days = between + 1
        return days > 0 ? days : nil
    }
}
