import Foundation

/// The design system's string tables, read from this module's own bundle
/// (AGENTS.md → Native string tables): a package can't read its host app's
/// catalog.
enum L10n {
    enum Table: String {
        case localizable = "Localizable"
        /// The sign-in steps and the business picker every app draws.
        case signIn = "SignIn"
        /// An order row's words: its tags and how it was paid.
        case orders = "Orders"
    }

    /// The language the module's strings resolve in, with the person's region,
    /// for the formatters that build a string around them (a list of spot
    /// numbers, an order's titles).
    static var locale: Locale { .strings(of: .module) }

    static func string(_ key: String.LocalizationValue, table: Table = .localizable) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    static func string(forKey key: String, table: Table = .localizable) -> String {
        String(localized: String.LocalizationValue(key), table: table.rawValue, bundle: .module)
    }

    /// A `%@` / `%lld` template filled with `arguments`. Read through
    /// `NSLocalizedString` so a plural variation in the catalog picks its
    /// form from the count, by the language's own rules.
    static func format(_ key: String, table: Table = .localizable, _ arguments: any CVarArg...) -> String {
        let template = NSLocalizedString(key, tableName: table.rawValue, bundle: .module, comment: "")
        return String(format: template, locale: .current, arguments: arguments)
    }
}
