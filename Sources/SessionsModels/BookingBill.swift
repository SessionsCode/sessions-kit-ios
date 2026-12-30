import Foundation

/// What a booking's orders were made of, line for line as their receipt
/// prints it — the web's `buildBookingBill`: each line at its price before
/// its fee, a subtotal, each per-ticket fee by its name ("Booking fee"), what
/// came off, the tax by jurisdiction with its rate ("GST (5%)", "QST
/// (9.975%)"), and the tip and donation, to the total.
///
/// The booked session's Payment details sheet draws it above what paid, so
/// the payments read as what settled that total.
public struct BookingBill: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public let id: String
        public let label: String
        /// "2 × $45.00" under a line that sold more than one; "4 tickets"
        /// under a rate sold in sets.
        public var detail: String? = nil
        /// Signed cents: a discount is negative.
        public let cents: Int
        /// `cents` in the booking's currency, as the sheet prints it.
        public var amount: String = ""
    }

    /// One order behind the booking, as much of it as the bill needs.
    public struct Order: Hashable, Sendable {
        public struct Item: Hashable, Sendable {
            public let id: String
            public let name: String
            public let quantity: Int
            /// One unit, its fee included.
            public let unitAmount: Int
            /// The per-ticket fee in `unitAmount`.
            public let feeAmount: Int
            public let feeName: String?
            /// Credits a pass or membership settled the line with.
            public let entitlementCreditAmount: Int
            /// More than one for a rate sold in sets ("Table of 4").
            public let quantityStep: Int
            /// The session the line is for; nil for one that isn't.
            public let sessionId: String?

            public init(
                id: String,
                name: String,
                quantity: Int,
                unitAmount: Int,
                feeAmount: Int = 0,
                feeName: String? = nil,
                entitlementCreditAmount: Int = 0,
                quantityStep: Int = 1,
                sessionId: String? = nil
            ) {
                self.id = id
                self.name = name
                self.quantity = quantity
                self.unitAmount = unitAmount
                self.feeAmount = feeAmount
                self.feeName = feeName
                self.entitlementCreditAmount = entitlementCreditAmount
                self.quantityStep = quantityStep
                self.sessionId = sessionId
            }
        }

        public let total: Int
        public let discountTotal: Int
        public let taxTotal: Int
        public let tipTotal: Int
        public let donationTotal: Int
        public let taxBreakdown: [SeatAdditionBill.TaxLine]
        public let items: [Item]

        public init(
            total: Int,
            discountTotal: Int = 0,
            taxTotal: Int = 0,
            tipTotal: Int = 0,
            donationTotal: Int = 0,
            taxBreakdown: [SeatAdditionBill.TaxLine] = [],
            items: [Item]
        ) {
            self.total = total
            self.discountTotal = discountTotal
            self.taxTotal = taxTotal
            self.tipTotal = tipTotal
            self.donationTotal = donationTotal
            self.taxBreakdown = taxBreakdown
            self.items = items
        }
    }

    /// The bill's words, resolved by the sheet.
    public struct Labels {
        public var subtotal: String
        public var total: String
        public var discount: String
        /// A per-ticket fee the line names none for.
        public var fee: String
        /// The one line for an order taxed with no split recorded.
        public var tax: String
        /// What a split leaves over beside its named lines.
        public var otherTax: String
        public var tip: String
        public var donation: String
        /// "2 × $45.00".
        public var quantity: (_ quantity: Int, _ amount: String) -> String
        /// "4 tickets", under a rate sold in sets, whose name has a number.
        public var ticketCount: (_ count: Int) -> String
        /// "GST (5%)".
        public var taxWithRate: (_ name: String, _ rate: String) -> String

        public init(
            subtotal: String,
            total: String,
            discount: String,
            fee: String,
            tax: String,
            otherTax: String,
            tip: String,
            donation: String,
            quantity: @escaping (_ quantity: Int, _ amount: String) -> String,
            ticketCount: @escaping (_ count: Int) -> String,
            taxWithRate: @escaping (_ name: String, _ rate: String) -> String
        ) {
            self.subtotal = subtotal
            self.total = total
            self.discount = discount
            self.fee = fee
            self.tax = tax
            self.otherTax = otherTax
            self.tip = tip
            self.donation = donation
            self.quantity = quantity
            self.ticketCount = ticketCount
            self.taxWithRate = taxWithRate
        }
    }

    public let items: [Row]
    public let subtotal: Row
    public let adjustments: [Row]
    public let total: Row

    /// Whether the subtotal row is drawn: only when something comes on or off
    /// it, as the web's `PaymentSummary` does. With nothing between them it
    /// would repeat the total.
    public var showsSubtotal: Bool { !adjustments.isEmpty }

    /// The bill, or nil when there is none worth drawing: no order, nothing
    /// on it, a line a pass or membership settled (that booking is paid in
    /// credits, and a price list over it would read as money the buyer never
    /// paid), or an order that also bought other dates (its receipt carries
    /// the whole order), as on the web.
    public init?(
        orders: [Order],
        sessionId: String?,
        labels: Labels,
        money: (Int) -> String,
        rate: (Int) -> String?
    ) {
        let lines = orders.flatMap(\.items)
        guard !lines.isEmpty else { return nil }
        guard !lines.contains(where: { $0.entitlementCreditAmount > 0 }) else { return nil }
        if let sessionId, lines.contains(where: { $0.sessionId != nil && $0.sessionId != sessionId }) {
            return nil
        }

        let rawItems = lines.map { line -> Row in
            let unit = line.unitAmount - line.feeAmount
            let detail: String? = line.quantity <= 1
                ? nil
                : line.quantityStep > 1
                    ? labels.ticketCount(line.quantity)
                    : labels.quantity(line.quantity, money(unit))
            return Row(id: "line:\(line.id)", label: line.name, detail: detail, cents: unit * line.quantity)
        }
        let rawSubtotal = Row(id: "subtotal", label: labels.subtotal, cents: rawItems.reduce(0) { $0 + $1.cents })

        var adjustments: [Row] = []
        // One row per fee the tickets were sold under, as the receipt adds them.
        var fees: [(name: String, unit: Int, count: Int)] = []
        for line in lines where line.feeAmount > 0 {
            let trimmed = line.feeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = trimmed.isEmpty ? labels.fee : trimmed
            if let index = fees.firstIndex(where: { $0.name == name && $0.unit == line.feeAmount }) {
                fees[index].count += line.quantity
            } else {
                fees.append((name, line.feeAmount, line.quantity))
            }
        }
        for fee in fees {
            adjustments.append(Row(
                id: "fee:\(fee.name):\(fee.unit)",
                label: fee.name,
                detail: fee.count > 1 ? labels.quantity(fee.count, money(fee.unit)) : nil,
                cents: fee.unit * fee.count
            ))
        }

        let discount = orders.reduce(0) { $0 + $1.discountTotal }
        if discount > 0 {
            adjustments.append(Row(id: "discount", label: labels.discount, cents: -discount))
        }

        // The tax by jurisdiction and rate, across every order; whatever the
        // named lines leave of the orders' tax is said once more, so the rows
        // add up.
        var taxes: [(jurisdiction: String, rate: Int, amount: Int)] = []
        for line in orders.flatMap(\.taxBreakdown) where line.amount > 0 {
            if let index = taxes.firstIndex(where: { $0.jurisdiction == line.jurisdiction && $0.rate == line.ratePartsPerMillion }) {
                taxes[index].amount += line.amount
            } else {
                taxes.append((line.jurisdiction, line.ratePartsPerMillion, line.amount))
            }
        }
        for tax in taxes {
            adjustments.append(Row(
                id: "tax:\(tax.jurisdiction):\(tax.rate)",
                label: rate(tax.rate).map { labels.taxWithRate(tax.jurisdiction, $0) } ?? tax.jurisdiction,
                cents: tax.amount
            ))
        }
        let unattributed = orders.reduce(0) { $0 + $1.taxTotal } - taxes.reduce(0) { $0 + $1.amount }
        if unattributed > 0 {
            adjustments.append(Row(id: "tax:other", label: taxes.isEmpty ? labels.tax : labels.otherTax, cents: unattributed))
        }

        let tip = orders.reduce(0) { $0 + $1.tipTotal }
        if tip > 0 {
            adjustments.append(Row(id: "tip", label: labels.tip, cents: tip))
        }
        let donation = orders.reduce(0) { $0 + $1.donationTotal }
        if donation > 0 {
            adjustments.append(Row(id: "donation", label: labels.donation, cents: donation))
        }
        func priced(_ row: Row) -> Row {
            var row = row
            row.amount = money(row.cents)
            return row
        }
        items = rawItems.map(priced)
        subtotal = priced(rawSubtotal)
        self.adjustments = adjustments.map(priced)
        total = priced(Row(id: "total", label: labels.total, cents: orders.reduce(0) { $0 + $1.total }))
    }
}
