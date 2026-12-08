import Foundation

/// This module's strings — the same accessor shape every swift-core module
/// uses (see AGENTS.md → Localization). `SessionsAccount` holds the buyer
/// apps' shared sign-in, checkout, gift card and account-settings screens, so
/// their copy lives in its own `Localizable.xcstrings`.
enum L10n {
    /// The module's string tables, one per `Resources/<Name>.xcstrings`.
    enum Table: String {
        case localizable = "Localizable"
    }

    static func string(_ key: String.LocalizationValue, table: Table = .localizable) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    static func string(forKey key: String, table: Table = .localizable) -> String {
        string(String.LocalizationValue(key), table: table)
    }

    static func format(_ key: String.LocalizationValue, table: Table = .localizable, _ arguments: any CVarArg...) -> String {
        String(format: string(key, table: table), locale: .current, arguments: arguments)
    }
}

extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// `PersonName { full }` — only `full` is public.
struct PersonNameData: Decodable, Sendable {
    let full: String
}
