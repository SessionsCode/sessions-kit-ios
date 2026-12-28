import Foundation

/// The one way the buyer apps write a session's times and days, in the app's
/// own language rather than the device's: French "16 h 30" and "ven. 18 déc.",
/// English "4:30 PM" and "Fri, Dec 18", Spanish "16:30" and "vie, 18 dic".
/// The hour is never padded: "6 h 30", "16 h 30", "6 h 30 – 7 h 20".
/// Every session, booking and schedule time in the buyer and staff apps reads
/// it — rows, sheets, the account's bookings, the kiosk — so a French app on
/// an English-region phone never says "4:30 PM", and one session never says
/// "9:30" in one place and "9 h 30" in the next. System-drawn controls (date
/// pickers) keep the device's own form.
/// Relative day words ("Aujourd'hui", "Demain") are the week list's own, never
/// this.
public enum SessionsDateFormat {
    /// The language the app's strings resolve in.
    public static var locale: Locale { L10n.locale }

    /// A time of day: "16 h 30", "4:30 PM", "16:30".
    public static func time(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        if writesHourWithH(locale) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return frenchTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    /// A start to an end: "9 h 30 – 10 h 20", "9:30 – 10:20 AM". A late show
    /// that ends after midnight reads "23:00 – 00:40", never with the dates an
    /// interval style adds when the day changes; a start with no end (or one
    /// a day or more on) is the start alone.
    public static func timeRange(start: Date, end: Date?, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        guard let end, end > start, end.timeIntervalSince(start) < 24 * 60 * 60 else {
            return time(start, timeZone: timeZone, locale: locale)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if !writesHourWithH(locale), calendar.isDate(start, inSameDayAs: end) {
            // The locale's own interval: "9:30 – 10:20 AM" says AM once.
            return (start..<end).formatted(Date.IntervalFormatStyle(locale: locale, timeZone: timeZone).hour().minute())
        }
        return "\(time(start, timeZone: timeZone, locale: locale)) – \(time(end, timeZone: timeZone, locale: locale))"
    }

    /// A day the short way: "ven. 18 déc.", "Fri, Dec 18".
    public static func shortDay(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).month(.abbreviated).day())
    }

    /// A day the short way and its time: "ven. 18 déc. · 16 h 30",
    /// "Fri, Dec 18 · 4:30 PM" — a booking row's when, a sign-in prompt's.
    public static func shortDayAndTime(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        "\(shortDay(date, timeZone: timeZone, locale: locale)) · \(time(date, timeZone: timeZone, locale: locale))"
    }

    /// A day and its time inside a sentence: "lun. 28 déc., 16 h 30",
    /// "Mon, Dec 28, 4:30 PM" — a sign-in prompt's, a toast's, what Siri
    /// says. Not ``shortDayAndTime(_:timeZone:locale:)``'s "·": a row's
    /// separator reads as a list mid-sentence, and Siri says it aloud.
    public static func shortDayAndTimeInSentence(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        "\(shortDay(date, timeZone: timeZone, locale: locale)), \(time(date, timeZone: timeZone, locale: locale))"
    }

    /// A calendar date with its year, the abbreviated way: "18 déc. 2026",
    /// "Dec 18, 2026" — when something was bought or booked.
    public static func date(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: timeZone))
    }

    /// The app language's date style, for the forms these helpers don't
    /// cover ("jeudi 24 décembre", "décembre 2026"): build on it with
    /// `.weekday(.wide).month(.wide).day()`. Never for a time of day —
    /// ``time(_:timeZone:locale:)`` writes French's "16 h 30".
    public static func style(timeZone: TimeZone = .autoupdatingCurrent, locale: Locale = locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: timeZone)
    }

    /// French writes the hour with an "h" ("16 h 30"), as Canada's and
    /// France's style guides do; the platform's own short time for a bare
    /// `fr` is "16:30".
    static func writesHourWithH(_ locale: Locale) -> Bool {
        locale.language.languageCode == .french
    }

    static func frenchTime(hour: Int, minute: Int) -> String {
        // A no-break space either side of the "h", so "16 h 30" never
        // breaks across a line.
        "\(hour)\u{00A0}h\u{00A0}\(minute < 10 ? "0" : "")\(minute)"
    }
}
