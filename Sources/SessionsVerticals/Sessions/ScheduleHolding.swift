import Foundation

/// What the viewer holds on a session they booked, as the schedule row's
/// Booked tag says it: the spots on a spot map ("Spot 9", "Spots 4, 6, 9"),
/// the party with no map ("You + 2"), else "Booked".
///
/// The same rule as the web's and the embed's `buildBookedTagLabel`
/// (`packages/internals/source/booking-display.ts`) and Android's
/// `ScheduleHolding`, so the row says the same words on every client.
public struct ScheduleHolding: Sendable, Hashable {
    /// Every spot the viewer's places sit on — their own booking's and each
    /// guest's — unique and in natural order.
    public let spotLabels: [String]
    /// How many people the places admit: the viewer's party and each guest.
    public let partySize: Int
    /// The activity's spots are seats (a performance); nil leaves it to the
    /// business's vocabulary.
    public let seats: Bool?

    public static let none = ScheduleHolding(spotLabels: [], partySize: 1)

    public init(spotLabels: [String], partySize: Int, seats: Bool? = nil) {
        self.spotLabels = Array(Set(spotLabels.filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        self.partySize = max(1, partySize)
        self.seats = seats
    }

    /// The longest run of labels spelled out, joined with ", ", before the
    /// rest become "+N" — the web's `BOOKED_TAG_SPOT_CHARACTERS`.
    nonisolated static let spotCharacters = 7

    /// "4, 6, 9", or "A4, A6 +1" once the labels run past the budget.
    nonisolated static func spotList(_ labels: [String]) -> String {
        var shown = 0
        var length = 0
        for label in labels {
            let next = length + (shown > 0 ? 2 : 0) + label.count
            if shown > 0, next > spotCharacters { break }
            length = next
            shown += 1
        }
        let list = labels.prefix(shown).joined(separator: ", ")
        let rest = labels.count - shown
        return rest > 0 ? "\(list) +\(rest)" : list
    }

    /// The tag's words for a confirmed place. `seatsByDefault` is the
    /// business's vocabulary, for an activity with no type of its own.
    func bookedLabel(seatsByDefault: Bool) -> String {
        if !spotLabels.isEmpty {
            let list = Self.spotList(spotLabels)
            let seat = seats ?? seatsByDefault
            let one = spotLabels.count == 1
            return switch (seat, one) {
            case (true, true): L10n.format("schedule.status.bookedSeat %@", list)
            case (true, false): L10n.format("schedule.status.bookedSeats %@", list)
            case (false, true): L10n.format("schedule.status.bookedSpot %@", list)
            case (false, false): L10n.format("schedule.status.bookedSpots %@", list)
            }
        }
        if partySize > 1 {
            return L10n.format("schedule.status.bookedParty %lld", partySize - 1)
        }
        return L10n.string("schedule.status.booked")
    }
}

extension ScheduleHolding {
    /// The same spots with no party: for a row whose party chip already
    /// shows the guests, so the tag says "Spots 4, 6" or "Booked", never
    /// "You + 2" over the chip.
    var withoutParty: ScheduleHolding {
        ScheduleHolding(spotLabels: spotLabels, partySize: 1, seats: seats)
    }
}
