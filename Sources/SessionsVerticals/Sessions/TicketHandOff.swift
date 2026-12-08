import Foundation
import SessionsModels

/// How many of one admission band a hand-off quoted.
public struct TicketQuantity: Hashable, Sendable {
    /// The price's raw id (a GlobalID is stripped).
    public let price: String
    public let quantity: Int

    public init(price: String, quantity: Int) {
        self.price = SpotIds.bare(price)
        self.quantity = quantity
    }
}

/// `?tickets=<price>:<quantity>,…` on a session's link — the bands a
/// hand-off that already knows the party ("2 Adult, 1 Child") opens the
/// booking with, as the web's `tickets-param.ts` reads them (#5368).
public enum TicketsParam {
    public static let name = "tickets"
    /// Most of one band a link can ask for; the booking clamps to what is left.
    static let maxPerBand = 50

    /// The bands `value` names, skipping any entry that isn't
    /// `<id>:<positive integer>`. A band named twice adds up.
    public static func parse(_ value: String?) -> [TicketQuantity] {
        guard let value, !value.isEmpty else { return [] }
        var order: [String] = []
        var totals: [String: Int] = [:]
        for entry in value.split(separator: ",") {
            guard let separator = entry.lastIndex(of: ":"), separator > entry.startIndex else { continue }
            let id = SpotIds.bare(entry[..<separator].trimmingCharacters(in: .whitespaces))
            guard !id.isEmpty,
                  let quantity = Int(entry[entry.index(after: separator)...].trimmingCharacters(in: .whitespaces)),
                  quantity >= 1
            else { continue }
            if totals[id] == nil { order.append(id) }
            totals[id] = min((totals[id] ?? 0) + quantity, maxPerBand)
        }
        return order.map { TicketQuantity(price: $0, quantity: totals[$0]!) }
    }

    /// The bands `url`'s `tickets` param names.
    public static func tickets(in url: URL) -> [TicketQuantity] {
        parse(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value)
    }
}

/// The bands a session link quoted, carried from where the link is read to
/// the booking it opens — the first place the app learns of the hand-off,
/// whichever screen shows the session. The booking takes them once, when it
/// opens on that session (``SessionBookingModel``).
@MainActor
public final class TicketHandOff {
    public static let shared = TicketHandOff()

    private var pending: (session: String, tickets: [TicketQuantity])?

    init() {}

    /// Quote `tickets` for the next booking of `session`; an empty quote
    /// drops any earlier one.
    public func offer(_ tickets: [TicketQuantity], for session: ID) {
        pending = tickets.isEmpty ? nil : (SpotIds.bare(session.rawValue), tickets)
    }

    /// Offers the bands `url` quotes for `session`, when it quotes any.
    public func offer(from url: URL, for session: ID) {
        let tickets = TicketsParam.tickets(in: url)
        if !tickets.isEmpty { offer(tickets, for: session) }
    }

    /// The bands quoted for `session`, once: taken, they are gone.
    func take(for session: ID) -> [TicketQuantity]? {
        guard let pending, pending.session == SpotIds.bare(session.rawValue) else { return nil }
        self.pending = nil
        return pending.tickets
    }
}

extension TicketSelection {
    /// A quote's bands one per seat, in the quote's order: "2 Adult, 1
    /// Student & senior" is `[adult, adult, student]`. Only types a seat can
    /// be sold at (none in sets), and no more than `limit` seats.
    public func seatQuote(_ tickets: [TicketQuantity], limit: Int) -> [ID] {
        var quote: [ID] = []
        for band in tickets {
            guard let type = types.first(where: { SpotIds.bare($0.id.rawValue) == band.price && !$0.soldInSets }) else { continue }
            for _ in 0..<band.quantity where quote.count < limit { quote.append(type.id) }
        }
        return quote
    }

    /// The tickets `seats` seats come to while a hand-off's quote stands: the
    /// first seats take the quote's types in turn, any past it the first type
    /// a seat can be sold at — the web's `quotedSeatTicketCounts`.
    public func quotedForSeats(_ seats: Int, quote: [ID]) -> TicketSelection {
        var next = self
        let single = types.filter { !$0.soldInSets }
        guard let fallback = single.first else { return self }
        var counts: [ID: Int] = [:]
        for seat in 0..<max(0, seats) {
            let quoted = seat < quote.count ? quote[seat] : nil
            let type = quoted.flatMap { id in single.first { $0.id == id } } ?? fallback
            counts[type.id, default: 0] += 1
        }
        for type in types { next.setQuantity(0, for: type) }
        for type in single { next.setQuantity(counts[type.id] ?? 0, for: type) }
        return next
    }

    /// The bands a hand-off quoted, picked as taps on their steppers would
    /// pick them (clamped to what is left); a price not on sale is skipped.
    public func applying(_ tickets: [TicketQuantity]) -> TicketSelection {
        var next = self
        for type in types { next.setQuantity(0, for: type) }
        for band in tickets {
            guard let type = types.first(where: { SpotIds.bare($0.id.rawValue) == band.price }) else { continue }
            next.setQuantity(next.quantity(type) + band.quantity, for: type)
        }
        return next
    }
}
