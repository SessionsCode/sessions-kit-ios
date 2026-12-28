import Foundation

public extension Locale {
    /// The language `bundle`'s strings resolve in, with the person's region:
    /// what a formatter that builds a string around those strings takes, so a
    /// list's "and" reads in the same language as the words beside it. A
    /// phone set to German shows an app that ships English, French and
    /// Spanish in English, and `Locale.current` alone would join its names
    /// with "und".
    static func strings(of bundle: Bundle, region: Locale = .current) -> Locale {
        strings(language: bundle.preferredLocalizations.first, region: region)
    }

    /// `language` ("fr") with `region`'s other settings; `region` itself when
    /// there is no language to resolve.
    static func strings(language: String?, region: Locale) -> Locale {
        guard let language else { return region }
        var components = Locale.Components(locale: region)
        var languageComponents = Locale.Language.Components(identifier: language)
        languageComponents.region = region.region
        components.languageComponents = languageComponents
        return Locale(components: components)
    }
}

public extension Array where Element == String {
    /// People's names as one list in `locale`: "Noor Haddad", "Noor Haddad
    /// and Priya Anand". Pass the module's strings locale
    /// (``Foundation/Locale/strings(of:region:)``), never `.current`.
    func listedNames(
        width: ListFormatStyle<StringStyle, [String]>.Width = .standard,
        locale: Locale
    ) -> String {
        formatted(.list(type: .and, width: width).locale(locale))
    }
}
