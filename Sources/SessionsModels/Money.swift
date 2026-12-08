import Foundation

/// The one way the apps turn a subunit amount (cents) into a price label, so
/// a price reads the same on every screen and in every app — and the same as
/// the web's `localization.currency.formatFromSubunits`: the currency's
/// *narrow* symbol ("$220.00" for a CAD business on an en-US device, never
/// "CA$220.00"), two decimal places, and the viewer's own grouping, decimal
/// separator and symbol position.
public enum Money {
    public enum Precision: Sendable {
        /// `$25` for a whole amount, `$25.50` otherwise. Opt-in; the Business
        /// apps show full cents like the web.
        case trimmed
        /// Always two places: `$25.00` — the web's `formatFromSubunits`, and
        /// the default for every buyer-facing price.
        case cents
        /// Rounded to whole units, `$12` for 1234 — for chart bars and axes,
        /// where cents are noise.
        case wholeUnits
    }

    /// An amount a buyer typed ("25", "5.50", "5,50", "1,000", "1 000,50 $")
    /// as subunits, or nil. The last `.` or `,` is the decimal mark when one or
    /// two digits follow it and nothing else does; every other `.`, `,` and
    /// space is grouping — so "5,50" is five-fifty, as a French buyer means it.
    /// The web (`@sessions-internal/core/money-input`) and Android read it the
    /// same way.
    public static func subunits(typed text: String) -> Int? {
        let cleaned = String(text.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") })
        guard cleaned.contains(where: \.isNumber) else { return nil }
        var whole = cleaned
        var fraction = "00"
        if let mark = cleaned.lastIndex(where: { $0 == "." || $0 == "," }) {
            let tail = cleaned[cleaned.index(after: mark)...]
            if (1...2).contains(tail.count), tail.allSatisfy(\.isNumber) {
                whole = String(cleaned[..<mark])
                fraction = tail.count == 1 ? tail + "0" : String(tail)
            }
        }
        let digits = whole.filter(\.isNumber)
        guard let units = Int(digits.isEmpty ? "0" : digits), let cents = Int(fraction) else { return nil }
        let (scaled, overflow) = units.multipliedReportingOverflow(by: 100)
        return overflow ? nil : scaled + cents
    }

    /// Formats `subunits` in `currencyCode` (any case) for the current locale.
    public static func format(
        _ subunits: Int,
        currencyCode: String,
        precision: Precision = .cents
    ) -> String {
        let major = Decimal(subunits) / 100
        let style = Decimal.FormatStyle.Currency(code: currencyCode.uppercased()).presentation(.narrow)
        switch precision {
        case .trimmed:
            return major.formatted(style.precision(.fractionLength(subunits % 100 == 0 ? 0 : 2)))
        case .cents:
            return major.formatted(style.precision(.fractionLength(2)))
        case .wholeUnits:
            return major.formatted(style.precision(.fractionLength(0)))
        }
    }

    /// ``format(_:currencyCode:precision:)`` at ``Precision/wholeUnits``.
    public static func wholeUnits(_ subunits: Int, currencyCode: String) -> String {
        format(subunits, currencyCode: currencyCode, precision: .wholeUnits)
    }
}
