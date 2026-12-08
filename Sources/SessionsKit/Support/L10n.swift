import Foundation

/// This module's strings — the same accessor shape every swift-core module
/// uses (see AGENTS.md → Localization). Sessions Kit's own copy (the
/// account button) lives in `Kit.xcstrings`; its screens' copy is
/// `SessionsBuyer`'s and the other modules'.
enum L10n {
    /// The module's string tables, one per `Resources/<Name>.xcstrings`.
    enum Table: String {
        case kit = "Kit"
    }

    static func string(_ key: String.LocalizationValue, table: Table = .kit) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    static func string(forKey key: String, table: Table = .kit) -> String {
        string(String.LocalizationValue(key), table: table)
    }
}
