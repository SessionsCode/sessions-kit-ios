import Foundation
import SessionsModels

/// The buyer's Update booking sheet reads its quote through
/// `PublicSeatAdditionPreview`; the bill itself is shared with the Business
/// app in `SessionsModels`.
extension SeatAdditionBill {
    init?(
        _ quote: SeatAdditionPreview,
        labels: Labels,
        money: (Int) -> String,
        rate: (Int) -> String?
    ) {
        self.init(
            lines: quote.lines.map {
                Line(name: $0.name, quantity: $0.quantity, amount: $0.amount, unitAmount: $0.unitAmount, feeAmount: $0.feeAmount, feeName: $0.feeName)
            },
            tax: quote.tax,
            amount: quote.amount,
            taxBreakdown: (quote.taxBreakdown ?? []).map {
                TaxLine(jurisdiction: $0.jurisdiction, amount: $0.amount, ratePartsPerMillion: $0.ratePartsPerMillion)
            },
            labels: labels,
            money: money,
            rate: rate
        )
    }
}

extension SeatAdditionBill.Labels {
    /// The buyer sheet's words.
    static var localized: SeatAdditionBill.Labels {
        SeatAdditionBill.Labels(
            subtotal: L10n.string("manage.update.moneySubtotal", table: .bookings),
            dueNow: L10n.string("manage.update.moneyDueNow"),
            discount: L10n.string("manage.update.moneyDiscount", table: .bookings),
            fee: L10n.string("manage.update.moneyFee", table: .bookings),
            tax: L10n.string("manage.update.moneyTax"),
            otherTax: L10n.string("manage.update.moneyOtherTax", table: .bookings),
            quantity: { quantity, amount in
                L10n.format("manage.update.moneyQuantity %lld %@", table: .bookings, quantity, amount)
            },
            taxWithRate: { name, rate in
                L10n.format("manage.update.moneyTaxWithRate %@ %@", table: .bookings, name, rate)
            }
        )
    }
}
