import Foundation
import SessionsDesignSystem
import SessionsModels

/// The words and times Discover draws, ported from the web discovery page and
/// its `formatSessionDateTime`, so a card
/// reads the same on the web, iPhone and Android.
enum DiscoveryFormat {
    // MARK: Dates

    /// "April 20 · 8:00am", or "August 7 · 1:30–2:15pm" with an end: the
    /// web's `formatSessionDateTime` without relative labels. The year shows
    /// only for a date before this year, and English uses the compact
    /// "8:00–9:00am" clock; every other language the app's own form ("8 h 00
    /// – 9 h 00"), in the app's language whatever the phone's region.
    static func sessionDateTime(
        start: Date,
        end: Date?,
        today: Date,
        timeZone: TimeZone,
        locale: Locale = SessionsDateFormat.locale
    ) -> String {
        "\(sessionDate(start, today: today, timeZone: timeZone, locale: locale)) · \(time(start, end: end, timeZone: timeZone, locale: locale))"
    }

    /// "April 20", or "April 20, 2025" for a date in an earlier year.
    static func sessionDate(_ date: Date, today: Date, timeZone: TimeZone, locale: Locale = SessionsDateFormat.locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).month(.wide).day()
        if calendar.component(.year, from: date) < calendar.component(.year, from: today) {
            style = style.year()
        }
        return date.formatted(style)
    }

    /// "8:00am", "8:00–9:00am", "11:30am–1:00pm" in English; the locale's own
    /// session time (and range) elsewhere: "8 h 00 – 9 h 00".
    static func time(_ start: Date, end: Date?, timeZone: TimeZone, locale: Locale = SessionsDateFormat.locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard locale.language.languageCode == .english else {
            return SessionsDateFormat.timeRange(start: start, end: end, timeZone: timeZone, locale: locale)
        }
        let from = calendar.dateComponents([.hour, .minute], from: start)
        let fromHour = from.hour ?? 0
        guard let end else { return clock(fromHour, from.minute ?? 0) + period(fromHour) }
        let to = calendar.dateComponents([.hour, .minute], from: end)
        let toHour = to.hour ?? 0
        if period(fromHour) == period(toHour) {
            return "\(clock(fromHour, from.minute ?? 0))–\(clock(toHour, to.minute ?? 0))\(period(toHour))"
        }
        return "\(clock(fromHour, from.minute ?? 0))\(period(fromHour))–\(clock(toHour, to.minute ?? 0))\(period(toHour))"
    }

    /// The short name of `timeZone` at `date` ("PST", "GMT+9") when its
    /// clock reads differently from `viewer`'s at that instant, else nil.
    /// Compares offsets, not names: Toronto and New York show the same
    /// hours. The web's `zoneLabelIfDifferent`.
    static func zoneLabel(
        _ date: Date,
        timeZone: TimeZone,
        viewer: TimeZone = .current,
        locale: Locale = SessionsDateFormat.locale
    ) -> String? {
        guard timeZone.secondsFromGMT(for: date) != viewer.secondsFromGMT(for: date) else { return nil }
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).timeZone(.specificName(.short))
        let name = date.formatted(style)
        return name.isEmpty ? nil : name
    }

    /// "November 16 · 6:30–7:30am PST" with the time and zone held on one
    /// line, so a narrow row breaks after the date's "·" rather than inside
    /// the range. The web's `keepTimeTogether`.
    static func keepingTimeTogether(_ label: String) -> String {
        guard let split = label.range(of: " · ", options: .backwards) else { return label }
        let time = label[split.upperBound...]
            .replacingOccurrences(of: " ", with: "\u{00A0}")
            .replacingOccurrences(of: "–", with: "\u{2060}–\u{2060}")
        return String(label[..<split.upperBound]) + time
    }

    private static func clock(_ hour: Int, _ minute: Int) -> String {
        let display = hour == 0 ? 12 : hour > 12 ? hour - 12 : hour
        return "\(display):\(minute < 10 ? "0" : "")\(minute)"
    }

    private static func period(_ hour: Int) -> String { hour >= 12 ? "pm" : "am" }

    /// "Booking-based", or "Next availability: Tue 10:00 AM" on the
    /// business's clock — a weekday and time, no date, as the web's
    /// `bookingAvailabilityLabel`.
    static func bookingAvailability(_ next: Date?, timeZone: TimeZone, locale: Locale = SessionsDateFormat.locale) -> String {
        guard let next else { return L10n.string("discover.bookingBased", table: .discovery) }
        let day = next.formatted(SessionsDateFormat.style(timeZone: timeZone, locale: locale).weekday(.abbreviated))
        let time = SessionsDateFormat.time(next, timeZone: timeZone, locale: locale)
        return L10n.format("discover.nextAvailability", table: .discovery, "\(day) \(time)")
    }

    // MARK: Businesses

    /// Every structure is `booking`: the business sells bookable time, not
    /// scheduled sessions, so its cards speak of availability.
    static func isBookingOnly(_ structures: [String]?) -> Bool {
        guard let structures, !structures.isEmpty else { return false }
        return structures.allSatisfy { $0 == "booking" }
    }

    /// The business's word for a session, one and many, mid-sentence
    /// ("class" / "classes"): the web's `sessionNouns`, resolved from its
    /// structures alone.
    static func sessionNouns(_ structures: [String]?) -> (one: String, other: String) {
        let term = BusinessVocabulary(structures: structures, activityTypes: nil).session.term
        return (
            BusinessVocabulary.inSentence(term, plural: false),
            BusinessVocabulary.inSentence(term, plural: true)
        )
    }

    /// "12 open classes", "1 open class", "50+ open classes".
    static func openSessions(_ count: Int, structures: [String]?) -> String {
        let nouns = sessionNouns(structures)
        if count > 50 {
            return L10n.format("discover.openSessionsManyPlural", table: .discovery, 50, nouns.other)
        }
        if count == 1 {
            return L10n.format("discover.openSessionsSingular", table: .discovery, count, nouns.one)
        }
        return L10n.format("discover.openSessionsPlural", table: .discovery, count, nouns.other)
    }

    /// The hero-block backdrop a business's cover band previews, when its
    /// public page has a visible hero with an image background, asked for at
    /// the band's size like the web's `?w=680&h=240`.
    static func heroBandImage(_ business: DiscoveryBusiness, origin: URL) -> (url: URL, thumbHash: String?)? {
        for block in business.channels?.public?.homePageBlocks ?? [] {
            guard block.kind == "hero", block.visible != false,
                  let image = block.hero?.background?.image,
                  let raw = image.url, !raw.isEmpty,
                  let url = URL(string: raw, relativeTo: origin)?.absoluteURL,
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { continue }
            components.queryItems = (components.queryItems ?? []) + [
                URLQueryItem(name: "w", value: "680"),
                URLQueryItem(name: "h", value: "240"),
            ]
            guard let sized = components.url else { continue }
            return (sized, image.thumbhash)
        }
        return nil
    }

    static func imageURL(_ image: DiscoveryImage?, origin: URL) -> URL? {
        guard let raw = image?.url, !raw.isEmpty else { return nil }
        return URL(string: raw, relativeTo: origin)?.absoluteURL
    }

    static func timeZone(_ identifier: String?) -> TimeZone {
        identifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    // MARK: Catalog

    private static let activityEmoji: [String: String] = Dictionary(
        DiscoveryCatalog.activityTypes.map { ($0.value, $0.emoji) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let activityCategory: [String: String] = Dictionary(
        DiscoveryCatalog.activityTypes.map { ($0.value, $0.category) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let highlightEmoji: [String: String] = Dictionary(
        DiscoveryCatalog.highlights.map { ($0.value, $0.emoji) },
        uniquingKeysWith: { first, _ in first }
    )

    /// "Pilates (mat)" — the web's `getActivityLabel`.
    static func activityLabel(_ type: String) -> String {
        L10n.string(forKey: "activityType.\(type)", table: .discovery)
    }

    static func activityEmoji(_ type: String) -> String { activityEmoji[type] ?? "⭐" }

    static func categoryLabel(_ id: String) -> String {
        L10n.string(forKey: "activityCategory.\(id)", table: .discovery)
    }

    static func category(of type: String) -> String { activityCategory[type] ?? "other" }

    static func highlightLabel(_ value: String) -> String {
        L10n.string(forKey: "highlight.\(value)", table: .discovery)
    }

    static func highlightEmoji(_ value: String) -> String { highlightEmoji[value] ?? "" }

    static let highlightValues: Set<String> = Set(DiscoveryCatalog.highlights.map(\.value))

    // MARK: Countries

    /// An ISO 3166-1 alpha-2 code from what a geocoder or the edge says:
    /// "ca" → "CA", "Canada" → "CA", anything unrecognisable → nil. The feed's
    /// country gate compares codes, and the geocoder answers with names.
    static func countryCode(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.count == 2, trimmed.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return trimmed.uppercased()
        }
        let folded = fold(trimmed)
        switch folded {
        case "can": return "CA"
        case "usa", "united states of america": return "US"
        default: break
        }
        return countryCodesByName[folded]
    }

    /// Every region's name, in English and the device's language, to its code.
    private static let countryCodesByName: [String: String] = {
        var names: [String: String] = [:]
        let locales = [Locale(identifier: "en"), Locale(identifier: "fr"), Locale(identifier: "es"), Locale.current]
        for region in Locale.Region.isoRegions {
            let code = region.identifier
            guard code.count == 2, code.allSatisfy(\.isLetter) else { continue }
            for locale in locales {
                if let name = locale.localizedString(forRegionCode: code) {
                    names[fold(name)] = names[fold(name)] ?? code
                }
            }
        }
        return names
    }()

    private static func fold(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
