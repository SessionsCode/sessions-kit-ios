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

/// What a session costs, as the first of its facts — the web's
/// `sessionPriceRow`: the cheapest single ticket type on sale ("From $25" when
/// the types differ, "$37 each in a group of 5" when only sets are on sale),
/// else the current early-bird tier, else the list price; "plus tax" when the
/// business adds tax at checkout; "Included" when the viewer's pass or
/// membership already covers it. A free or unpriced session has no price row
/// at all.
public struct SessionPrice: Sendable, Hashable {
    public let label: String
    public let plusTax: Bool

    public init?(
        tickets: [QuotableTicket],
        tierPrice: Int?,
        listPrice: Int?,
        covered: Bool,
        taxAddedAtCheckout: Bool,
        currencyCode: String
    ) {
        if covered {
            label = L10n.string("sessionPrice.included")
            plusTax = false
            return
        }
        if let quote = TicketPriceQuote(tickets) {
            let amount = Money.format(quote.min, currencyCode: currencyCode)
            if let size = quote.setSize {
                label = String(format: L10n.string("sessionPrice.eachInGroup %@ %lld"), amount, size)
            } else {
                label = quote.max == quote.min ? amount : String(format: L10n.string("sessionPrice.from %@"), amount)
            }
            plusTax = taxAddedAtCheckout
            return
        }
        guard let cents = tierPrice ?? listPrice, cents > 0 else { return nil }
        label = Money.format(cents, currencyCode: currencyCode)
        plusTax = taxAddedAtCheckout
    }
}
