import Foundation

/// One jurisdiction's part of a quote's tax: "QST", 1,197.
public struct CheckoutTaxLine: Decodable, Sendable, Hashable {
    public let jurisdiction: String
    public let amount: Int
}

public struct CheckoutTaxRow: Identifiable, Sendable, Hashable {
    public let id: String
    public let label: String
    public let cents: Int
}

/// The tax rows of a checkout summary: one per jurisdiction, named as the
/// receipt names them, or the one fallback row when the quote has no split to
/// show. None when there is no tax. The web's `checkoutTaxRows`.
public func checkoutTaxRows(
    lines: [CheckoutTaxLine],
    taxCents: Int,
    fallbackLabel: String
) -> [CheckoutTaxRow] {
    guard taxCents > 0 else { return [] }
    guard !lines.isEmpty else {
        return [CheckoutTaxRow(id: "tax", label: fallbackLabel, cents: taxCents)]
    }
    return lines.enumerated().map { index, line in
        CheckoutTaxRow(id: "\(index):\(line.jurisdiction)", label: line.jurisdiction, cents: line.amount)
    }
}
