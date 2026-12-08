//
//  DateOrdering.swift
//  SessionsModels
//
//  Never write `<=` or `>=` between two `Date`s in the Sessions apps: use these.
//
//  The iOS 27.2 SDK (Xcode 27.2) declares `Date.<=` and `Date.>=` in
//  Foundation, and an app built with it links those two as weak symbols. On an
//  iPhone running iOS 27.2 they resolved to nothing, so every `someDate <= other`
//  called address 0 and crashed (Sessions Go's My sessions, ScoreKeep at
//  launch). Simulators on older runtimes fall back to Swift's own
//  `Comparable` default and never show it. `<` and `==` have been in
//  Foundation for years, so these are built on them alone. A build check
//  fails any device build (every app, not just ScoreKeep) that references
//  either symbol.
//

import Foundation

extension Date {
    /// `self <= other`, without Foundation's `Date.<=`.
    @inlinable public func isAtOrBefore(_ other: Date) -> Bool { !(other < self) }

    /// `self >= other`, without Foundation's `Date.>=`.
    @inlinable public func isAtOrAfter(_ other: Date) -> Bool { !(self < other) }
}
