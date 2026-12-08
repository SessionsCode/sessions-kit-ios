import Foundation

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

        public let total: Int
        public let balanceDue: Int
        public let fundings: [Funding]
        /// What has come back on it already, summed.
        public let refunded: Int

        public init(total: Int, balanceDue: Int, fundings: [Funding], refunded: Int) {
            self.total = total
            self.balanceDue = balanceDue
            self.fundings = fundings
            self.refunded = refunded
        }
    }

    /// The pass or membership one of the booking's lines was settled with.
    public struct Credit: Sendable, Hashable {
        public enum Kind: Sendable, Hashable { case pass, membership }
        public let kind: Kind
        public let name: String?

        public init(kind: Kind, name: String?) {
            self.kind = kind
            self.name = name
        }
    }

    /// Money paid, every order together. Only money: a write-off and the
    /// release a cancellation records fund an order without anyone paying.
    public let paid: Int
    /// What every order still owes.
    public let balanceDue: Int
    /// What has been refunded already (a party that gave up some places).
    public let refunded: Int
    public let credit: Credit?
    /// No order and no line stand behind the booking (a comp), or the order
    /// cost nothing — the web's `FreePayment`.
    public let isFree: Bool
    /// The booking's order receipt, host-relative as the server hands it
    /// (`Purchase.receipt.url`); nil while the order is pending or asked
    /// without it.
    public let receiptLink: String?

    public init(orders: [Order], credit: Credit?, hasItems: Bool, receiptLink: String? = nil) {
        self.receiptLink = receiptLink
        let money = orders.flatMap(\.fundings).filter { $0.source != "waived" && $0.source != "released" }
        self.paid = money.reduce(0) { $0 + $1.amount }
        self.balanceDue = orders.reduce(0) { $0 + max($1.balanceDue, 0) }
        self.refunded = orders.reduce(0) { $0 + $1.refunded }
        self.credit = credit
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
    public enum Method: Sendable, Hashable { case pass, membership, later }

    public let id: String
    /// The method's tile; nil when the booking doesn't say what paid.
    public let method: Method?
    public let label: String
    public let detail: String?
    public let amount: String?

    public init(id: String, method: Method?, label: String, detail: String? = nil, amount: String? = nil) {
        self.id = id
        self.method = method
        self.label = label
        self.detail = detail
        self.amount = amount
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
            lines.append(.init(id: "credit", method: credit.kind == .membership ? .membership : .pass, label: name))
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
            lines.append(.init(
                id: "paid",
                method: nil,
                label: L10n.string("booking.payment.paidLabel"),
                detail: detail.isEmpty ? nil : detail.joined(separator: " · "),
                // What the buyer is still out: a refund comes off what they paid.
                amount: money(paid - back)
            ))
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

    public init(title: String, subtitle: String?, receiptLink: String? = nil, lines: [BookedPaymentChipLine] = []) {
        self.title = title
        self.subtitle = subtitle
        self.receiptLink = receiptLink
        self.lines = lines
    }

    public init?(_ payment: BookingPayment, money: (Int) -> String) {
        guard let title = payment.title(money: money) else { return nil }
        self.init(
            title: title,
            subtitle: payment.subtitle(money: money),
            receiptLink: payment.receiptLink,
            lines: payment.chipLines(money: money)
        )
    }
}
