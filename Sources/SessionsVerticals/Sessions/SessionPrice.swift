import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// One ticket type a buyer can pick right now, as a "From" price reads it:
/// what one costs all-in, and how many are bought at a time.
public struct QuotableTicket: Sendable, Hashable {
    public let amount: Int
    public let quantityStep: Int

    public init(amount: Int, quantityStep: Int? = nil) {
        self.amount = amount
        self.quantityStep = max(1, quantityStep ?? 1)
    }
}

/// The web's `quoteTicketPrices` (`@sessions-internal/core/ticket-price-quote`):
/// the lowest and highest price on offer, leaving out group rates sold in sets
/// whenever a single ticket is on offer — a "$36 each, groups of 5" is no
/// single ticket's price. Only when every ticket type is a set does it quote
/// one, with `setSize` saying how many it takes. Callers pass only what is on
/// offer, so a sold-out or closed tier never sets the quote.
public struct TicketPriceQuote: Sendable, Hashable {
    public let min: Int
    public let max: Int
    /// Nil for single tickets; the cheapest set's size when every price is a set.
    public let setSize: Int?

    public init?(_ tickets: [QuotableTicket]) {
        let singles = tickets.filter { $0.quantityStep == 1 }
        if let low = singles.map(\.amount).min(), let high = singles.map(\.amount).max() {
            min = low
            max = high
            setSize = nil
            return
        }
        guard let cheapest = tickets.min(by: {
            ($0.amount, $0.quantityStep) < ($1.amount, $1.quantityStep)
        }), let high = tickets.map(\.amount).max() else { return nil }
        min = cheapest.amount
        max = high
        setSize = cheapest.quantityStep
    }
}

/// The viewer's own pass or membership that pays for a session, for the price
/// row's "Use 10-class pass" over "4 left": its name, the credits it has
/// left (nil when it doesn't count down), and which it is, for its tile.
public struct SessionPaymentCredit: Sendable, Hashable {
    public let name: String
    public let remaining: Int?
    public let isMembership: Bool

    public init?(name: String?, remaining: Int?, isMembership: Bool = false) {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        self.name = name
        self.remaining = remaining
        self.isMembership = isMembership
    }
}

/// What one admission is called — the unit a price is per: the web
/// vocabulary's `admission`.
public enum SessionPriceUnit: Sendable, Hashable {
    case person, player, ticket
}

/// What a session costs, as the first of its facts — the web's
/// `sessionPriceRow`: the cheapest single ticket type on sale ("From $25" when
/// the types differ, "$37 each in a group of 5" when only sets are on sale),
/// else the current early-bird tier, else the list price, over what it is per
/// ("Per person + tax", the web's `sessionPriceUnitLabel`); "Included" when
/// the viewer's pass or membership already covers it. A free or unpriced
/// session has no price row at all.
///
/// Before the viewer books, a price a pass can pay leads with that instead
/// (the web's `sessionPaymentWaysRow`): their own pass or membership, led by
/// its tile, over what it has left ("Use 10-class pass" over "4 left",
/// "Unlimited") — the price isn't theirs to pay, so it isn't said — else
/// "Passes available" over the drop-in price, led by the business's pass card.
public struct SessionPrice: Sendable, Hashable {
    public let label: String
    /// Kept for callers that draw "plus tax" beside the label; the tax is in
    /// the subtitle now, so this is always false.
    public let plusTax: Bool
    /// Under the label: what is left on the viewer's pass, the drop-in price,
    /// or what the price is per.
    public let subtitle: String?
    /// A pass is how to pay — the viewer's own pass or membership, or one
    /// for sale ("Passes available"): the row leads with its tile in place of
    /// the price glyph.
    public let tile: ProductCardKind?
    /// The part of `label` set apart in semibold: the viewer's own pass or
    /// membership's name ("Use **10-class pass**"). Nil when the label names
    /// nothing of theirs.
    public private(set) var emphasis: String? = nil

    public init?(
        tickets: [QuotableTicket],
        tierPrice: Int?,
        listPrice: Int?,
        covered: Bool,
        taxAddedAtCheckout: Bool,
        currencyCode: String,
        credit: SessionPaymentCredit? = nil,
        passesForSale: Bool = false,
        unit: SessionPriceUnit = .person
    ) {
        plusTax = false
        if covered, credit == nil {
            label = L10n.string("sessionPrice.included")
            subtitle = nil
            tile = nil
            return
        }
        if let quote = TicketPriceQuote(tickets) {
            let amount = Money.format(quote.min, currencyCode: currencyCode)
            if let size = quote.setSize {
                label = String(format: L10n.string("sessionPrice.eachInGroup %@ %lld"), amount, size)
            } else {
                label = quote.max == quote.min ? amount : String(format: L10n.string("sessionPrice.from %@"), amount)
            }
            subtitle = Self.per(.ticket, plusTax: taxAddedAtCheckout)
            tile = nil
            return
        }
        guard let cents = tierPrice ?? listPrice, cents > 0 else {
            guard covered else { return nil }
            label = L10n.string("sessionPrice.included")
            subtitle = nil
            tile = nil
            return
        }
        let amount = Money.format(cents, currencyCode: currencyCode)
        if let credit {
            label = L10n.string("sessionPrice.use \(credit.name)")
            emphasis = credit.name
            subtitle = credit.remaining.map { L10n.string("sessionPrice.creditsLeft \($0)") }
                ?? L10n.string("sessionPrice.unlimited")
            tile = credit.isMembership ? .membership : .pass
        } else if passesForSale {
            label = L10n.string("sessionPrice.passesAvailable")
            subtitle = taxAddedAtCheckout
                ? L10n.string("sessionPrice.dropInPlusTax \(amount)")
                : L10n.string("sessionPrice.dropIn \(amount)")
            // The business's pass card: the thing the row is offering.
            tile = .pass
        } else {
            label = amount
            subtitle = Self.per(unit, plusTax: taxAddedAtCheckout)
            tile = nil
        }
    }

    /// "Per person", "Per ticket + tax".
    static func per(_ unit: SessionPriceUnit, plusTax: Bool) -> String {
        let name = switch unit {
        case .person: "person"
        case .player: "player"
        case .ticket: "ticket"
        }
        return L10n.string(forKey: plusTax ? "sessionPrice.perPlusTax.\(name)" : "sessionPrice.per.\(name)")
    }
}
