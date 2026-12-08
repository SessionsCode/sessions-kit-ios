import Foundation
import SessionsModels

/// What checkout asks of the buyer for each guest — the business's setting
/// (`RegistrationParticipantPolicy.guestDetails`).
public enum GuestDetailsRequirement: String, Sendable, Hashable {
    /// Nothing: a name or email given is kept, but neither is needed.
    case none
    /// A name; the email is optional. The server's default.
    case name
    /// A name and an email.
    case nameAndEmail
}

/// One guest the buyer brings, beyond the primary place.
public struct PartyGuest: Identifiable, Sendable, Hashable {
    /// Stable for the row's life, so its fields keep focus as rows come and go.
    public let id: String
    public var name = ""
    public var email = ""
}

/// A guest just taken off a booking and the seat (bare id) they sat in,
/// kept for a few seconds' Undo.
public struct RemovedPartyGuest: Identifiable, Sendable, Hashable {
    public let guest: PartyGuest
    public let spot: String?
    public var id: String { guest.id }
}

/// The people one booking is for: the buyer's own place (or the one person
/// they book for) plus the guests they add, each with the details the
/// business asks for and, on a map, a spot of their own — the web's
/// `BookingParty`. Checkout sends one session item per person, which the
/// server writes as one booking with an admission each.
public struct BookingParty: Sendable, Hashable {
    /// The web's `MAX_SEATS_PER_ORDER`: the most places one checkout takes.
    public static let maxSize = 10

    public private(set) var guests: [PartyGuest] = []
    private var nextKey = 1

    public init() {}

    /// Places in the order: the primary one plus every guest.
    public var size: Int { 1 + guests.count }

    /// Adds an empty guest row and answers its id.
    @discardableResult
    public mutating func add() -> String {
        let id = "guest-\(nextKey)"
        nextKey += 1
        guests.append(PartyGuest(id: id))
        return id
    }

    public mutating func remove(_ id: String) {
        guests.removeAll { $0.id == id }
    }

    public mutating func setName(_ name: String, for id: String) {
        guard let index = guests.firstIndex(where: { $0.id == id }) else { return }
        guests[index].name = name
    }

    public mutating func setEmail(_ email: String, for id: String) {
        guard let index = guests.firstIndex(where: { $0.id == id }) else { return }
        guests[index].email = email
    }

    public mutating func reset() {
        guests = []
    }

    /// What stops a guest being booked.
    public enum Problem: Sendable, Hashable {
        case name
        case email
    }

    /// What stops this guest being booked under `requirement`, or nil. An
    /// address given is checked whatever the setting: a typo would send the
    /// guest's confirmation nowhere.
    public static func problem(_ guest: PartyGuest, requirement: GuestDetailsRequirement) -> Problem? {
        let name = guest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = guest.email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty, !looksLikeEmail(email) { return .email }
        if requirement == .none { return nil }
        if name.isEmpty { return .name }
        if requirement == .nameAndEmail, email.isEmpty { return .email }
        return nil
    }

    /// Every guest has what the business asks for.
    public func isComplete(_ requirement: GuestDetailsRequirement) -> Bool {
        guests.allSatisfy { Self.problem($0, requirement: requirement) == nil }
    }

    /// The guests as checkout sends them, in row order: blanks are absent,
    /// not empty strings.
    var checkoutGuests: [ParticipantInput.Guest] {
        guests.map { guest in
            ParticipantInput.Guest(name: guest.name.nilIfBlank, email: guest.email.nilIfBlank)
        }
    }

    /// The web's check, deliberately loose: something, an @, a dot.
    static func looksLikeEmail(_ value: String) -> Bool {
        value.range(of: #".+@.+\..+"#, options: .regularExpression) != nil
    }

    /// Whether "Add a guest" can add one more person: the session lets the
    /// buyer book for others, a ticket order isn't counting its people on
    /// steppers, it isn't a waitlist join, the viewer is signed in (booking
    /// for someone else needs an account to manage it from), no family
    /// member is picked, and the order has room under the per-order limit.
    /// A full room is the server's to say: checkout holds every place first.
    public static func canAdd(
        participantsMode: ParticipantsMode,
        sellsTickets: Bool,
        joinsWaitlist: Bool,
        signedIn: Bool,
        familyMemberSelected: Bool,
        size: Int
    ) -> Bool {
        guard participantsMode != .selfOnly, !sellsTickets, !joinsWaitlist, signedIn, !familyMemberSelected else {
            return false
        }
        return size < maxSize
    }

    /// Which picked spot each row of the party sits in. A row keeps its spot
    /// for as long as the spot stays picked, whatever order a re-read lists
    /// the holds in; a newly picked spot fills the first row without one; a
    /// spot let go of frees its row. Rows past the party's size are dropped —
    /// the web's `assignPartySpots`.
    public static func assignSpots(previous: [String?], selected: [String], rows: Int) -> [String?] {
        let picked = Set(selected)
        var next: [String?] = (0..<max(0, rows)).map { index in
            guard index < previous.count, let spot = previous[index], picked.contains(spot) else { return nil }
            return spot
        }
        var placed = Set(next.compactMap { $0 })
        for spot in selected where !placed.contains(spot) {
            guard let empty = next.firstIndex(where: { $0 == nil }) else { break }
            next[empty] = spot
            placed.insert(spot)
        }
        return next
    }
}
