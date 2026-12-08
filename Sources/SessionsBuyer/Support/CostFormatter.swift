#if canImport(UIKit)
import Foundation
import SessionsModels

/// Lightweight currency formatter for session / product costs expressed in
/// subunits (cents), shared by the white label, Sessions Kit and Sessions Go.
public enum CostFormatter {
    /// Format a subunit amount (e.g. `1500`) as a locale-aware price label
    /// through the shared `Money.format`: `$15.00`, with the narrow symbol, as the
    /// web's `formatFromSubunits` and the Android app write it.
    public static func format(subunits: Int, currencyCode: String = "CAD") -> String {
        Money.format(subunits, currencyCode: currencyCode)
    }

    /// Format that falls back to a localized "Free" label when the cost is zero.
    public static func formatOrFree(subunits: Int, currencyCode: String = "CAD") -> String {
        subunits == 0
            ? L10n.string("cost.free")
            : format(subunits: subunits, currencyCode: currencyCode)
    }
}
#endif
