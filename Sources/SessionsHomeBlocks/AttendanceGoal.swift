import Foundation
import Observation
import SessionsModels

/// The buyer's own attendance goal at one business — "3 classes a week" —
/// kept on this device, as the web keeps it in the browser
/// (`packages/ui-compositions/account/savedGoal.ts`). Set from the milestone
/// sheet; the account card's corner counts toward it.
public struct AttendanceGoal: Sendable, Hashable {
    public enum Cadence: String, Sendable, Hashable, CaseIterable {
        case week, month
    }

    /// A goal tops out at one a day for a month.
    public static let maxCount = 31
    /// Where the stepper starts when there is no goal yet.
    public static let defaultCount = 3

    public let count: Int
    public let cadence: Cadence

    public init(count: Int, cadence: Cadence) {
        self.count = min(max(count, 1), Self.maxCount)
        self.cadence = cadence
    }

    /// "3:week", the stored form (Android stores the same).
    var stored: String { "\(count):\(cadence.rawValue)" }

    init?(stored: String) {
        let parts = stored.split(separator: ":")
        guard parts.count == 2, let count = Int(parts[0]), count > 0,
              let cadence = Cadence(rawValue: String(parts[1])) else { return nil }
        self.init(count: count, cadence: cadence)
    }

    /// How many confirmed places fall in the goal's current period — this
    /// Monday-start week, or this calendar month — in the business's time
    /// zone. Each booking counts once. The web's `countInGoalPeriod`.
    public static func countInPeriod(
        _ places: [HomeAccountSummary.GoalPlace],
        cadence: Cadence,
        timeZone: TimeZone,
        now: Date = Date()
    ) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2 // Monday
        let component: Calendar.Component = cadence == .week ? .weekOfYear : .month
        guard let period = calendar.dateInterval(of: component, for: now) else { return 0 }
        var counted = Set<ID>()
        for place in places where period.contains(place.startAt) {
            counted.insert(place.id)
        }
        return counted.count
    }
}

/// Where goals are kept: per signed-in person, per business. Observable, so
/// every card showing the goal redraws the moment it is saved.
@MainActor
@Observable
public final class AttendanceGoalStore {
    public static let shared = AttendanceGoalStore()

    /// Bumped on every save, so views reading a goal track changes.
    private var revision = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static func key(userId: ID, businessId: ID) -> String {
        "sessions.attendanceGoal.\(userId).\(businessId)"
    }

    public func goal(userId: ID?, businessId: ID?) -> AttendanceGoal? {
        _ = revision
        guard let userId, let businessId,
              let stored = defaults.string(forKey: Self.key(userId: userId, businessId: businessId))
        else { return nil }
        return AttendanceGoal(stored: stored)
    }

    /// Saves the goal, or clears it with nil.
    public func setGoal(_ goal: AttendanceGoal?, userId: ID, businessId: ID) {
        let key = Self.key(userId: userId, businessId: businessId)
        if let goal {
            defaults.set(goal.stored, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        revision += 1
    }
}
