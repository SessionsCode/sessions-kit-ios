import Foundation

// Never `<=`, `>=`, `max`, or `a...b` between two `Date`s here: on an iPhone
// running iOS 27.2, an app built with the 27.2 SDK calls Foundation's
// `Date.<=` / `Date.>=` at address 0 and crashes (see `DateOrdering.swift` in
// SessionsModels, which this target doesn't depend on). `<` alone is safe.
extension Date {
    /// `self <= other`, without Foundation's `Date.<=`.
    @inlinable func isAtOrBefore(_ other: Date) -> Bool { !(other < self) }

    /// The later of two dates, without `max` (which calls `>=`).
    @inlinable func later(_ other: Date) -> Date { self < other ? other : self }

    /// `self...end`, without the range's `<=` check; an end before `self`
    /// is clamped to `self`.
    @inlinable func through(_ end: Date) -> ClosedRange<Date> {
        ClosedRange(uncheckedBounds: (self, end < self ? self : end))
    }
}
