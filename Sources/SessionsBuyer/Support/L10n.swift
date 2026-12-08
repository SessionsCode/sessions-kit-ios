#if canImport(UIKit)
import Foundation

/// This module's strings — the same accessor shape every swift-core module
/// uses (see AGENTS.md → Localization). `SessionsBuyer` holds the white
/// label's buyer screens, which Sessions Kit draws too, so their copy lives
/// in its own `Buyer.xcstrings`.
enum L10n {
    /// The module's string tables, one per `Resources/<Name>.xcstrings`.
    enum Table: String {
        case buyer = "Buyer"
    }

    static func string(_ key: String.LocalizationValue, table: Table = .buyer) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    static func string(forKey key: String, table: Table = .buyer) -> String {
        string(String.LocalizationValue(key), table: table)
    }

    static func format(_ key: String.LocalizationValue, table: Table = .buyer, _ arguments: any CVarArg...) -> String {
        String(format: string(key, table: table), locale: .current, arguments: arguments)
    }
}
#endif
