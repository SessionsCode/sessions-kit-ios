import Foundation

/// What new places cost, row for row as the booking's bill draws an order —
/// the web's `additionBill` over `buildBookingBill`: each ticket type at its
/// price before its fee, a subtotal, the per-ticket fee by its name
/// ("Booking fee"), what a discount took off, then each tax by jurisdiction
/// with its rate ("GST (5%)", "QST (9.975%)"), to what is due now.
///
/// Shared by the buyer's Update booking sheet (SessionsVerticals) and the
/// Business app's, which each read `seatAdditionPreview` in their own
/// document and hand its lines here.
public struct SeatAdditionBill: Hashable, Sendable {
    public struct Row: Hashable, Sendable, Identifiable {
        public let id: String
        public let label: String
        /// "2 × $34.00" under a row that counts more than one.
        public var detail: String? = nil
        /// Signed cents: a discount is negative.
        public let cents: Int
    }

    /// One line of the quote: a ticket type, or the session's one place.
    public struct Line: Hashable, Sendable {
        public let name: String
        public let quantity: Int
        /// After any automatic price and before tax.
        public let amount: Int
        /// One place before a discount and tax, its fee included; nil when
        /// the host didn't select it.
        public let unitAmount: Int?
        /// The per-ticket fee in `unitAmount` ("Booking fee").
        public let feeAmount: Int?
        public let feeName: String?

        public init(name: String, quantity: Int, amount: Int, unitAmount: Int?, feeAmount: Int?, feeName: String?) {
            self.name = name
            self.quantity = quantity
            self.amount = amount
            self.unitAmount = unitAmount
            self.feeAmount = feeAmount
            self.feeName = feeName
        }
    }

    /// One jurisdiction's part of the tax, with its rate: GST at 50,000 ppm.
    public struct TaxLine: Hashable, Sendable {
        public let jurisdiction: String
        public let amount: Int
        public let ratePartsPerMillion: Int

        public init(jurisdiction: String, amount: Int, ratePartsPerMillion: Int) {
            self.jurisdiction = jurisdiction
            self.amount = amount
            self.ratePartsPerMillion = ratePartsPerMillion
        }
    }

    public let items: [Row]
    public let subtotal: Row
    public let adjustments: [Row]
    public let due: Row

    /// Whether the subtotal row is drawn: only when something comes on or off
    /// it (a fee, a discount, a tax), as the web's `PaymentSummary` and
    /// Android do. With nothing between them it would repeat the total.
    public var showsSubtotal: Bool { !adjustments.isEmpty }

    /// The bill's words, resolved by the sheet.
    public struct Labels {
        public var subtotal: String
        /// The closing row: "Due now" for a buyer, "Added to the balance ·
        /// 2 places" on staff's ledger.
        public var dueNow: String
        public var discount: String
        /// A per-ticket fee the price names none for.
        public var fee: String
        /// The one row for a tax with no split.
        public var tax: String
        /// What a split leaves over beside its named rows.
        public var otherTax: String
        /// "2 × $34.00".
        public var quantity: (_ quantity: Int, _ amount: String) -> String
        /// "GST (5%)".
        public var taxWithRate: (_ name: String, _ rate: String) -> String

        public init(
            subtotal: String,
            dueNow: String,
            discount: String,
            fee: String,
            tax: String,
            otherTax: String,
            quantity: @escaping (_ quantity: Int, _ amount: String) -> String,
            taxWithRate: @escaping (_ name: String, _ rate: String) -> String
        ) {
            self.subtotal = subtotal
            self.dueNow = dueNow
            self.discount = discount
            self.fee = fee
            self.tax = tax
            self.otherTax = otherTax
            self.quantity = quantity
            self.taxWithRate = taxWithRate
        }
    }

    /// The bill, or nil when the quote can't be drawn this way — a line
    /// without its price, or lines and tax that don't add up to the amount
    /// (places a pass settles part of) — and the sheet keeps a row per type.
    public init?(
        lines: [Line],
        tax: Int,
        amount: Int,
        taxBreakdown: [TaxLine],
        labels: Labels,
        money: (Int) -> String,
        rate: (Int) -> String?
    ) {
        guard !lines.isEmpty else { return nil }
        let priced = lines.compactMap { line in line.unitAmount.map { (line, $0) } }
        guard priced.count == lines.count else { return nil }
        guard lines.reduce(0, { $0 + $1.amount }) + tax == amount else { return nil }

        items = priced.enumerated().map { index, pair in
            let (line, unitAmount) = pair
            let unit = unitAmount - (line.feeAmount ?? 0)
            return Row(
                id: "line:\(index)",
                label: line.name,
                detail: line.quantity > 1 ? labels.quantity(line.quantity, money(unit)) : nil,
                cents: unit * line.quantity
            )
        }
        subtotal = Row(id: "subtotal", label: labels.subtotal, cents: items.reduce(0) { $0 + $1.cents })

        var adjustments: [Row] = []
        // One row per fee the tickets were sold under, by name and amount.
        var fees: [(name: String, unit: Int, count: Int)] = []
        for (line, _) in priced {
            let feeAmount = line.feeAmount ?? 0
            guard feeAmount > 0 else { continue }
            let trimmed = line.feeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = trimmed.isEmpty ? labels.fee : trimmed
            if let index = fees.firstIndex(where: { $0.name == name && $0.unit == feeAmount }) {
                fees[index].count += line.quantity
            } else {
                fees.append((name, feeAmount, line.quantity))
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

        let discount = priced.reduce(0) { sum, pair in
            sum + max(0, pair.1 * pair.0.quantity - pair.0.amount)
        }
        if discount > 0 {
            adjustments.append(Row(id: "discount", label: labels.discount, cents: -discount))
        }

        // Each tax by jurisdiction and rate; what the split leaves of `tax`
        // is said once more, so the rows add up.
        var taxes: [(jurisdiction: String, rate: Int, amount: Int)] = []
        for line in taxBreakdown where line.amount > 0 {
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
        let unattributed = tax - taxes.reduce(0) { $0 + $1.amount }
        if unattributed > 0 {
            adjustments.append(Row(id: "tax:other", label: taxes.isEmpty ? labels.tax : labels.otherTax, cents: unattributed))
        }
        self.adjustments = adjustments
        due = Row(id: "due", label: labels.dueNow, cents: amount)
    }

    /// A rate in parts per million as a percentage in `locale` — 99,750 →
    /// "9.975%" — or nil for no rate. The web's `formatTaxRate`.
    public static func formatRate(_ ratePartsPerMillion: Int, locale: Locale = .current) -> String? {
        guard ratePartsPerMillion > 0 else { return nil }
        return (Double(ratePartsPerMillion) / 1_000_000)
            .formatted(.percent.precision(.fractionLength(0...3)).locale(locale))
    }
}
