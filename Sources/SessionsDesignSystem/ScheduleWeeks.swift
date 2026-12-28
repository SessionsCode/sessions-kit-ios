import SwiftUI

public extension Calendar {
    /// The first day of the week in the app's own language — Monday in
    /// French and Spanish, Sunday in English — as the web reads it from
    /// `Intl.Locale#getWeekInfo()` and Android from `WeekFields.of(locale)`.
    /// Not the device's region: a French app on a phone set to the United
    /// States still starts its weeks on Monday, so every client agrees.
    static let sessionsFirstWeekday: Int = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = L10n.locale
        return calendar.firstWeekday
    }()

    /// The viewer's calendar with its weeks starting on
    /// ``sessionsFirstWeekday``: what a schedule's week header, strip and
    /// list lay a week out on.
    static var sessionsSchedule: Calendar {
        Calendar.current.startingWeeksInAppLanguage
    }

    /// This calendar with its weeks starting on ``sessionsFirstWeekday``.
    var startingWeeksInAppLanguage: Calendar {
        var calendar = self
        calendar.firstWeekday = Self.sessionsFirstWeekday
        return calendar
    }
}

/// A schedule's rows by week, then by day — the list layout's sections. Each
/// week becomes one section whose header (``ScheduleWeekHeader``) stays
/// pinned under the bar while its days scroll, so a long list always says
/// which week it's in: "This week", "Next week", "Dec 21 – 27".
public struct ScheduleWeek<Item>: Identifiable {
    public struct Day: Identifiable {
        public let date: Date
        public let items: [Item]
        public var id: Date { date }
    }

    /// The week's first day, on the calendar's own first weekday.
    public let start: Date
    public let days: [Day]
    public var id: Date { start }

    /// `items` by week and day, in the order given: pass them sorted
    /// soonest first for what's coming, latest first for what's past. An item
    /// with no date is left out.
    public static func group(
        _ items: [Item],
        date: (Item) -> Date?,
        calendar: Calendar = .sessionsSchedule
    ) -> [ScheduleWeek] {
        var weeks: [ScheduleWeek] = []
        var weekStart: Date?
        var days: [Day] = []
        var dayStart: Date?
        var dayItems: [Item] = []

        func closeDay() {
            if let dayStart, !dayItems.isEmpty { days.append(Day(date: dayStart, items: dayItems)) }
            dayItems = []
        }
        func closeWeek() {
            closeDay()
            if let weekStart, !days.isEmpty { weeks.append(ScheduleWeek(start: weekStart, days: days)) }
            days = []
        }

        for item in items {
            guard let when = date(item) else { continue }
            let day = calendar.startOfDay(for: when)
            let week = calendar.dateInterval(of: .weekOfYear, for: when)?.start ?? day
            if week != weekStart {
                closeWeek()
                weekStart = week
                dayStart = day
            } else if day != dayStart {
                closeDay()
                dayStart = day
            }
            dayItems.append(item)
        }
        closeWeek()
        return weeks
    }
}

public extension ScheduleWeek {
    /// How many items the week holds, for its header's count.
    var count: Int { days.reduce(0) { $0 + $1.items.count } }
}

/// The rules behind a buyer's schedule's Week layout drawn as one list (the
/// web's `weekAgenda`): which day the list starts on, which days it shows,
/// and which day is on screen for the week strip to ring. Days are the
/// starts of days, in order.
public enum ScheduleWeekAgenda {
    /// The day the list starts on: the nearest day from `today` with
    /// anything on it. A week wholly ahead (or behind) starts on its first
    /// day with something on; with nothing on, today (in this week) or the
    /// week's first day, so the empty state has a day to stand on.
    public static func startDay(days: [Date], today: Date, count: (Date) -> Int) -> Date? {
        // `!(a < b)` rather than `>=`: see `DateOrdering` in SessionsModels.
        let upcoming = days.filter { !($0 < today) }
        let pool = upcoming.isEmpty ? days : upcoming
        return pool.first { count($0) > 0 } ?? pool.first
    }

    /// The days the list shows: the week from `start` on, reaching back to
    /// `earlier` when the viewer tapped an earlier day that has something on.
    public static func days(_ days: [Date], from start: Date?, reachingBackTo earlier: Date? = nil) -> [Date] {
        guard let start else { return days }
        var from = start
        if let earlier, earlier < start, days.contains(earlier) { from = earlier }
        return days.filter { !($0 < from) }
    }

    /// The day on screen: the first whose sessions still reach below `line`
    /// (the foot of the pinned strip and the day's own heading), else the
    /// last. `bottoms` are each day's foot, in the list's order.
    public static func activeDay(_ bottoms: [(day: Date, bottom: CGFloat)], line: CGFloat) -> Date? {
        bottoms.first { $0.bottom > line }?.day ?? bottoms.last?.day
    }
}

/// The words for a week: "This week", "Next week", "Last week", else its
/// dates. The range is always given too, as the header's second line.
public enum ScheduleWeekTitle {
    public static func title(for start: Date, calendar: Calendar = .sessionsSchedule, now: Date = .now) -> String {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let weeks = calendar.dateComponents([.weekOfYear], from: thisWeek, to: start).weekOfYear ?? 0
        switch weeks {
        case 0: return L10n.string("schedule.week.this")
        case 1: return L10n.string("schedule.week.next")
        case -1: return L10n.string("schedule.week.last")
        default: return range(for: start, calendar: calendar)
        }
    }

    /// "Dec 7 – 13", or "Dec 28 – Jan 3" across a month — in the locale's
    /// own interval form ("7–13 déc.", "7–13 dic"), never stitched by hand.
    public static func range(for start: Date, calendar: Calendar = .sessionsSchedule, wideMonth: Bool = false) -> String {
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        // Across a new year the interval style names both years ("28 déc.
        // 2026 – 3 janv. 2027"), which overruns the week list's end pill and
        // says nothing a week needs: each end in its month and day instead,
        // "28 déc. – 3 janv.", as the web and Android write it.
        if calendar.component(.year, from: start) != calendar.component(.year, from: end) {
            var day = Date.FormatStyle(date: .omitted, time: .omitted, locale: SessionsDateFormat.locale)
            day.calendar = calendar
            day.timeZone = calendar.timeZone
            let format = day.month(wideMonth ? .wide : .abbreviated).day()
            return "\(start.formatted(format)) – \(end.formatted(format))"
        }
        var style = Date.IntervalFormatStyle(date: .omitted, time: .omitted, locale: SessionsDateFormat.locale)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        // "14–20 décembre", the week list's heading; "Dec 14 – 20" in a row.
        return (start..<end).formatted(style.month(wideMonth ? .wide : .abbreviated).day())
    }

    /// A formatted date as a heading: its first letter capitalised, as
    /// French and Spanish write one ("Vendredi 11 décembre"), where the
    /// formatter gives it lowercase.
    public static func headingCase(_ text: String, locale: Locale = .current) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: locale) + text.dropFirst()
    }

    /// Whether the range is worth repeating under the title: not when the
    /// title already is the range.
    static func showsRange(for start: Date, calendar: Calendar = .sessionsSchedule, now: Date = .now) -> Bool {
        title(for: start, calendar: calendar, now: now) != range(for: start, calendar: calendar)
    }
}

/// A week's header in a schedule list, pinned under the bar while its days
/// scroll by: the week's name, its dates beside it, and how many sessions
/// it holds — on the screen's own background, so the rows pass under it,
/// with a hairline that only shows once something is under it.
public struct ScheduleWeekHeader: View {
    @Environment(\.brandTheme) private var brand
    private let start: Date
    private let count: Int?
    private let background: Color?

    /// `count` is the sessions the week holds; nil draws none.
    /// `background` is the page's own colour, when it isn't the brand's
    /// secondary surface (Go's Schedule, on the app's background).
    public init(start: Date, count: Int? = nil, background: Color? = nil) {
        self.start = start
        self.count = count
        self.background = background
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            Text(ScheduleWeekTitle.title(for: start))
                .font(SessionsTypography.sectionTitle)
                .foregroundStyle(brand.surfacePrimaryText)
            if ScheduleWeekTitle.showsRange(for: start) {
                Text(ScheduleWeekTitle.range(for: start))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            if let count, count > 0 {
                Text(count, format: .number)
                    .font(SessionsTypography.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(brand.accentTextColor)
                    .padding(.horizontal, SessionsSpacing.sm)
                    .padding(.vertical, 2)
                    .background(brand.accentColor.opacity(0.14), in: Capsule())
                    .accessibilityLabel(L10n.format("schedule.week.count %lld", count))
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // The page's own colour, a touch translucent so the rows read as
            // passing under it rather than being cut off.
            Rectangle()
                .fill((background ?? brand.surfaceSecondaryBackground).opacity(0.94))
                .background(.ultraThinMaterial)
                // A little taller than the header, upward: pinned under a
                // search drawer, it covers the drawer's clear strip so no
                // row shows above it; mid-list it only overlaps the empty
                // gap before the week.
                .padding(.top, -12)
                .ignoresSafeArea(edges: .horizontal)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A day's heading inside a week: "Tuesday, December 15", the weekday and
/// month in full and the day's number, with Today said in the accent.
public struct ScheduleWeekDayHeading: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.calendar) private var calendar
    private let date: Date

    public init(_ date: Date) {
        self.date = date
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Text(ScheduleWeekTitle.headingCase(date.formatted(SessionsDateFormat.style().weekday(.wide).month(.wide).day())))
                .font(SessionsTypography.rowTitleStrong)
                .foregroundStyle(brand.surfacePrimaryText)
            if calendar.isDateInToday(date) {
                Text(L10n.string("schedule.today"))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.accentOnColor)
                    .padding(.horizontal, SessionsSpacing.sm)
                    .padding(.vertical, 2)
                    .background(brand.accentColor, in: Capsule())
            } else if calendar.isDateInTomorrow(date) {
                Text(L10n.string("schedule.tomorrow"))
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

public extension BrandTheme {
    /// This brand's accent as ink on a page that isn't the brand's own — a
    /// list spanning businesses (Go's Schedule) painting each row's time in
    /// its business's colour. The accent where it reads at 3:1 on the page
    /// (white, or black when dark), else its text accent, else nil: the
    /// caller keeps its own accent rather than a colour that disappears.
    func accentInk(onDarkPage dark: Bool) -> Color? {
        let page = dark ? MonogramColor.Rgb(red: 0, green: 0, blue: 0) : MonogramColor.Rgb(red: 255, green: 255, blue: 255)
        for hex in [accentHex, accentTextHex].compactMap({ $0 }) {
            if let rgb = MonogramColor.parseHex(hex), MonogramColor.contrast(rgb, page) >= 3 {
                return Color(hex: hex)
            }
        }
        return nil
    }
}
