import Foundation
import SessionsDesignSystem
import SessionsModels

/// What a booked buyer paid, for the session page's money row in place of the
/// list price: the web booking page's "Paid $54.62" (its `paid` timeline line),
/// with what is still owed and what a pass or membership covered. Read off the
/// booking's orders — `purchase` and every `laterPurchases` — the way the web's
/// ledger reads them.
public struct BookingPayment: Sendable, Hashable {
    /// One order behind the booking.
    public struct Order: Sendable, Hashable {
        /// One way the order was funded: `payment`, `giftCard`, `external`,
        /// `waived` or `released`.
        public struct Funding: Sendable, Hashable {
            public let source: String
            public let amount: Int

            public init(source: String, amount: Int) {
                self.source = source
                self.amount = amount
            }
        }

        /// A card that paid toward the order (`Purchase.cards`): its brand,
        /// last four, the wallet it was paid from and what it paid.
        public struct Card: Sendable, Hashable {
            public let brand: String
            public let last4: String
            /// `applePay`, `googlePay`, `samsungPay`, `link` or `other`; nil
            /// for a card typed in or on file.
            public let wallet: String?
            public let amount: Int

            public init(brand: String, last4: String, wallet: String? = nil, amount: Int) {
                self.brand = brand
                self.last4 = last4
                self.wallet = wallet
                self.amount = amount
            }
        }

        public let total: Int
        public let balanceDue: Int
        public let fundings: [Funding]
        /// What has come back on it already, summed.
        public let refunded: Int
        public let cards: [Card]

        public init(total: Int, balanceDue: Int, fundings: [Funding], refunded: Int, cards: [Card] = []) {
            self.total = total
            self.balanceDue = balanceDue
            self.fundings = fundings
            self.refunded = refunded
            self.cards = cards
        }
    }

    /// The pass or membership one of the booking's lines was settled with.
    public struct Credit: Sendable, Hashable {
        public enum Kind: Sendable, Hashable { case pass, membership }
        public let kind: Kind
        public let name: String?
        /// Its own artwork, as the wallet draws its card.
        public let artURL: URL?
        /// The entitlement itself, whose purchase page its line opens.
        public let entitlementId: ID?

        public init(kind: Kind, name: String?, artURL: URL? = nil, entitlementId: ID? = nil) {
            self.kind = kind
            self.name = name
            self.artURL = artURL
            self.entitlementId = entitlementId
        }
    }

    /// Money paid for the booking, every order together. Only money: a
    /// write-off and the release a cancellation records fund an order without
    /// anyone paying. The booking's own (`Booking.paidAmount`) when the
    /// server says it: on a basket of classes, its lines' share.
    public let paid: Int
    /// What every order still owes.
    public let balanceDue: Int
    /// What has been refunded already (a party that gave up some places) —
    /// the booking's own (`Booking.refundedAmount`) when the server says it,
    /// so another class's refund on the same basket is not counted.
    public let refunded: Int
    public let credit: Credit?
    /// The cards that paid, the same card on several orders as one.
    public let cards: [Order.Card]
    /// No order and no line stand behind the booking (a comp), or the order
    /// cost nothing — the web's `FreePayment`.
    public let isFree: Bool
    /// The booking's order receipt, host-relative as the server hands it
    /// (`Purchase.receipt.url`); nil while the order is pending or asked
    /// without it.
    public let receiptLink: String?
    /// What the orders were made of, for the Payment details sheet's bill
    /// (`BookingBill`); empty when the booking was read without it.
    public let billOrders: [BookingBill.Order]
    /// The booked session, so an order that also bought other dates draws
    /// no bill here.
    public let sessionId: String?

    /// `paid` and `refunded`, when given, are the booking's own
    /// (`Booking.paidAmount`, `refundedAmount`) and win over the orders'
    /// totals: on a basket of three $35 classes with one refunded, the
    /// orders' read "$70.00" with another class's "$35.00 refunded".
    public init(
        orders: [Order],
        credit: Credit?,
        hasItems: Bool,
        receiptLink: String? = nil,
        paid ownPaid: Int? = nil,
        refunded ownRefunded: Int? = nil,
        billOrders: [BookingBill.Order] = [],
        sessionId: String? = nil
    ) {
        self.receiptLink = receiptLink
        self.billOrders = billOrders
        self.sessionId = sessionId
        let money = orders.flatMap(\.fundings).filter { $0.source != "waived" && $0.source != "released" }
        self.paid = ownPaid ?? money.reduce(0) { $0 + $1.amount }
        self.balanceDue = orders.reduce(0) { $0 + max($1.balanceDue, 0) }
        self.refunded = ownRefunded ?? orders.reduce(0) { $0 + $1.refunded }
        self.credit = credit
        var cards: [Order.Card] = []
        for card in orders.flatMap(\.cards) {
            if let index = cards.firstIndex(where: { $0.brand == card.brand && $0.last4 == card.last4 && $0.wallet == card.wallet }) {
                let same = cards[index]
                cards[index] = .init(brand: same.brand, last4: same.last4, wallet: same.wallet, amount: same.amount + max(card.amount, 0))
            } else {
                cards.append(.init(brand: card.brand, last4: card.last4, wallet: card.wallet, amount: max(card.amount, 0)))
            }
        }
        self.cards = cards
        self.isFree = credit == nil && (
            (orders.isEmpty && !hasItems) ||
            (!orders.isEmpty && orders.allSatisfy { $0.total == 0 && $0.balanceDue <= 0 && $0.fundings.isEmpty })
        )
    }

    /// Whether the buyer handed over anything for the place — money, or a
    /// pass or membership credit — so cancelling it has something to return.
    /// What is still owed isn't: a pay-later booking that has paid nothing
    /// has no refund to rule out.
    public var paidSomething: Bool { paid > 0 || credit != nil }

    /// The row's title: "Paid $54.62", "Paid with 10-class pass",
    /// "Balance due · $40.00" or "Free". Nil when the orders say nothing a
    /// buyer would read as a payment.
    public func title(money: (Int) -> String) -> String? {
        if paid > 0 {
            return String(format: L10n.string("booking.payment.paid %@"), money(paid))
        }
        if let credit {
            if let name = credit.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return String(format: L10n.string("booking.payment.paidWith %@"), name)
            }
            return L10n.string(forKey: credit.kind == .membership ? "booking.payment.paidWithMembership" : "booking.payment.paidWithPass")
        }
        if balanceDue > 0 {
            return String(format: L10n.string("booking.payment.balanceDue %@"), money(balanceDue))
        }
        return isFree ? L10n.string("booking.payment.free") : nil
    }

    /// Under the title: what is still owed after a payment, and what has come
    /// back already. Nil when the title says it all.
    public func subtitle(money: (Int) -> String) -> String? {
        var parts: [String] = []
        if paid > 0 || credit != nil, balanceDue > 0 {
            parts.append(String(format: L10n.string("booking.payment.balanceDue %@"), money(balanceDue)))
        }
        if refunded > 0 {
            parts.append(String(format: L10n.string("booking.payment.refunded %@"), money(refunded)))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// One line of the booked row's payment card: a method that paid, with its
/// tile, what it has left or what is owed, and the amount — the web's
/// `BookedPaymentLine`.
public struct BookedPaymentChipLine: Sendable, Hashable, Identifiable {
    public enum Method: Sendable, Hashable {
        /// A pass or membership, as a mini version of its own card: its
        /// artwork when it has one, else the business's mark on its colour.
        case pass(art: URL? = nil)
        case membership(art: URL? = nil)
        /// A card, as its brand's own little card — or, tapped from Apple Pay
        /// or Google Pay, that wallet's own mark.
        case card(brand: String?, wallet: String? = nil)
        case later
    }

    /// What tapping the line opens: the pass or membership that paid (its
    /// purchase page, which lists every booking made with it), or the
    /// order's receipt for a card.
    public enum Target: Sendable, Hashable {
        case entitlement(id: SessionsModels.ID)
        case receipt
    }

    public let id: String
    /// The method's tile; nil when the booking doesn't say what paid.
    public let method: Method?
    public let label: String
    public let detail: String?
    public let amount: String?
    /// What VoiceOver says in place of `label` where it reads badly aloud:
    /// "Visa ending in 4242" for "Visa •••• 4242".
    public let spokenLabel: String?
    /// What tapping the line opens; nil where it has nothing of its own.
    public let target: Target?

    public init(id: String, method: Method?, label: String, detail: String? = nil, amount: String? = nil, spokenLabel: String? = nil, target: Target? = nil) {
        self.id = id
        self.method = method
        self.label = label
        self.detail = detail
        self.amount = amount
        self.spokenLabel = spokenLabel
        self.target = target
    }

    func with(detail: String? = nil, amount: String? = nil) -> BookedPaymentChipLine {
        .init(id: id, method: method, label: label, detail: detail ?? self.detail, amount: amount ?? self.amount, spokenLabel: spokenLabel, target: target)
    }

    /// A card that paid, as a line: its brand's tile, "Visa •••• 4242" (or
    /// "Apple Pay •••• 4242"), and VoiceOver's "Apple Pay, Visa ending in
    /// 4242" — the brand the tile shows, which the bullets don't say.
    public static func card(brand: String, last4: String, wallet: String?, amount: String?) -> BookedPaymentChipLine {
        let spoken = PaymentCardLabel.spoken(brand: brand == "unknown" ? nil : brand, last4: last4)
        return .init(
            id: "card:\(brand):\(last4):\(wallet ?? "")",
            method: .card(brand: brand, wallet: wallet),
            label: cardLabel(brand: brand, last4: last4, wallet: wallet),
            amount: amount,
            spokenLabel: walletName(wallet).map { "\($0), \(spoken)" } ?? spoken,
            // A card opens the order's receipt.
            target: .receipt
        )
    }

    /// The card a line was paid with, as its title. Where the tile already
    /// draws the method's own mark — Apple Pay's, Google Pay's, or a known
    /// brand's — the title is the last four alone, "•••• 4242", rather than
    /// the mark again in words. Otherwise the method is named: a wallet with
    /// no mark of its own, "Link •••• 4242" (the tile is the card's brand); a
    /// brand with no art, "Interac •••• 4242"; an unknown one, "Card •••• 4242".
    public static func cardLabel(brand: String?, last4: String?, wallet: String? = nil) -> String {
        let known = brand.flatMap { $0.isEmpty || $0 == "unknown" ? nil : PaymentCardMark.name($0) }
        let name = walletName(wallet) ?? known ?? L10n.string("receipt.card", table: .account)
        guard let last4, !last4.isEmpty else { return name }
        let tileNamesIt = PaymentWalletMark.hasMark(wallet)
            || (walletName(wallet) == nil && PaymentWalletMark.brandHasArt(brand))
        return tileNamesIt ? "•••• \(last4)" : "\(name) •••• \(last4)"
    }

    /// A wallet's own name. A name, so never translated.
    static func walletName(_ wallet: String?) -> String? {
        switch wallet {
        case "applePay": "Apple Pay"
        case "googlePay": "Google Pay"
        case "samsungPay": "Samsung Pay"
        case "link": "Link"
        default: nil
        }
    }
}

extension BookingPayment {
    /// The payment card's lines, as the web's `bookedPaymentLinesFromBooking`
    /// draws them: the pass or membership that paid, then the money — what
    /// was paid less what came back, with what is still owed and what was
    /// refunded under it — or, with nothing paid, what is owed later.
    public func chipLines(money: (Int) -> String) -> [BookedPaymentChipLine] {
        var lines: [BookedPaymentChipLine] = []
        if let credit, let name = credit.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            lines.append(.init(
                id: "credit",
                method: credit.kind == .membership ? .membership(art: credit.artURL) : .pass(art: credit.artURL),
                label: name,
                target: credit.entitlementId.map { .entitlement(id: $0) }
            ))
        }
        let back = min(refunded, paid)
        if paid > 0 {
            var detail: [String] = []
            if balanceDue > 0 {
                detail.append(String(format: L10n.string("booking.payment.stillDue %@"), money(balanceDue)))
            }
            if back > 0 {
                detail.append(String(format: L10n.string("booking.payment.refundedAmount %@"), money(back)))
            }
            // Each card that paid as its own line, its brand the tile and
            // "Visa •••• 4242" the title; money that came some other way (a
            // gift card, the desk) as a "Paid" line.
            var moneyLines: [BookedPaymentChipLine] = cards.map { card in
                .card(brand: card.brand, last4: card.last4, wallet: card.wallet, amount: money(card.amount))
            }
            let byCard = min(cards.reduce(0) { $0 + $1.amount }, paid)
            if paid - byCard > 0 {
                moneyLines.append(.init(id: "paid", method: nil, label: L10n.string("booking.payment.paidLabel"), amount: money(paid - byCard)))
            }
            // One way the money came: what the buyer is still out, a refund
            // taken off what they paid.
            if moneyLines.count == 1 {
                moneyLines[0] = moneyLines[0].with(amount: money(paid - back))
            }
            // What is still owed and what came back, under the last line.
            if !detail.isEmpty, let last = moneyLines.indices.last {
                moneyLines[last] = moneyLines[last].with(detail: detail.joined(separator: " · "))
            }
            lines.append(contentsOf: moneyLines)
        } else if balanceDue > 0 {
            lines.append(.init(id: "later", method: .later, label: L10n.string("booking.payment.payLater"), amount: money(balanceDue)))
        }
        return lines
    }
}

/// A booking's payment, ready to draw: the booked row's payment card (its
/// lines, and the receipt its ⋯ opens) once the viewer holds a confirmed
/// place — in place of the list price, which is no longer theirs to weigh.
public struct BookingPaymentLine: Sendable, Hashable {
    public let title: String
    public let subtitle: String?
    /// The order's receipt, opened from the card's ⋯ ("View receipt").
    public let receiptLink: String?
    /// The payment card's lines (`BookingPayment.chipLines`).
    public let lines: [BookedPaymentChipLine]
    /// What the order was made of, for the card's Payment details sheet;
    /// nil where there is no bill to draw (`BookingBill`).
    public let bill: BookingBill?

    public init(
        title: String,
        subtitle: String?,
        receiptLink: String? = nil,
        lines: [BookedPaymentChipLine] = [],
        bill: BookingBill? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.receiptLink = receiptLink
        self.lines = lines
        self.bill = bill
    }

    public init?(_ payment: BookingPayment, money: (Int) -> String) {
        guard let title = payment.title(money: money) else { return nil }
        let bill = BookingBill(
            orders: payment.billOrders,
            sessionId: payment.sessionId,
            labels: .localized,
            money: money,
            rate: { SeatAdditionBill.formatRate($0) }
        )
        self.init(
            title: title,
            subtitle: payment.subtitle(money: money),
            receiptLink: payment.receiptLink,
            lines: payment.chipLines(money: money),
            bill: bill
        )
    }
}

extension BookingBill.Labels {
    /// The Payment details sheet's words: the web's
    /// `components.bookingCharges.bill.*`.
    static var localized: BookingBill.Labels {
        BookingBill.Labels(
            subtotal: L10n.string("receipt.subtotal", table: .account),
            total: L10n.string("receipt.total", table: .account),
            discount: L10n.string("manage.update.moneyDiscount", table: .bookings),
            fee: L10n.string("manage.update.moneyFee", table: .bookings),
            tax: L10n.string("manage.update.moneyTax"),
            otherTax: L10n.string("manage.update.moneyOtherTax", table: .bookings),
            tip: L10n.string("receipt.tip", table: .account),
            donation: L10n.string("receipt.donation", table: .account),
            quantity: { quantity, amount in
                L10n.format("manage.update.moneyQuantity %lld %@", table: .bookings, quantity, amount)
            },
            ticketCount: { count in
                L10n.format("booking.bill.ticketCount %lld", table: .bookings, count)
            },
            taxWithRate: { name, rate in
                L10n.format("manage.update.moneyTaxWithRate %@ %@", table: .bookings, name, rate)
            }
        )
    }
}
