import SwiftUI
import SessionsDesignSystem

// The member's own attendance on a challenge, drawn over its window — a port
// of the web's `challengeCalendarLayout`
// and `ChallengeActivityCalendar`. Every date here is a `YYYY-MM-DD` key in the
// business's time zone, exactly as the API reports it, and is never re-read
// in the viewer's zone.

/// A day of attendance, as `ChallengeAttendanceDay` reports it.
struct ChallengeAttendanceDay: Sendable, Hashable, Decodable {
    let date: String
    let sessionCount: Int
    let participantCount: Int
}

/// `ChallengeRegistration.attendance`: the window, today and the days
/// something happened on.
struct ChallengeAttendance: Sendable, Hashable, Decodable {
    let start: String
    let end: String
    let today: String
    let sessionCount: Int
    let days: [ChallengeAttendanceDay]
}

/// How densely the calendar is drawn — chosen by the window's length, never
/// by how much was attended, so one challenge looks the same everywhere.
enum ChallengeCalendarDensity: Sendable, Equatable {
    /// Up to five weeks: day numbers, pips on a day with more than one session.
    case weeks
    /// Up to half a year: one small month grid per month.
    case months
    /// Anything longer: weeks across, weekdays down, colour only.
    case year
}

struct ChallengeCalendarCell: Sendable, Hashable {
    let date: String
    let dayOfMonth: Int
    let sessionCount: Int
    /// Inside the challenge's window; padding days are drawn as paper.
    let inWindow: Bool
    /// After today — the room still to come.
    let upcoming: Bool
    let isToday: Bool
    /// The day's share of the window's busiest day (floored at two), or nil
    /// for a day with nothing on it.
    let intensity: Double?

    var attended: Bool { sessionCount > 0 }

    /// The six-step ramp the web paints in: q1…q5 and full, or nil for none.
    var step: Int? {
        guard let intensity, intensity.isFinite, intensity > 0 else { return nil }
        if intensity >= 1 { return 5 }
        if intensity >= 0.8 { return 4 }
        if intensity >= 0.6 { return 3 }
        if intensity >= 0.4 { return 2 }
        if intensity >= 0.2 { return 1 }
        return 0
    }
}

struct ChallengeCalendarMonth: Sendable, Hashable {
    let year: Int
    /// 1-based.
    let month: Int
    /// Monday-first; nil before the 1st.
    let cells: [ChallengeCalendarCell?]
}

struct ChallengeCalendarLayout: Sendable, Hashable {
    let density: ChallengeCalendarDensity
    /// Monday-first weeks, for `weeks` and `year`.
    let weeks: [[ChallengeCalendarCell]]
    /// One grid per month, for `months`.
    let months: [ChallengeCalendarMonth]
    /// How many days held at least one session.
    let activeDayCount: Int

    static let maxWeeksDays = 35
    static let maxMonthsDays = 186
    /// Attending once a day is what attending looks like; scaling against at
    /// least two keeps a once-a-day rhythm mid-ramp.
    static let intensityScaleFloor = 2

    /// Lays the attendance out over its window. The whole window is drawn,
    /// past today included; an attended day outside it widens the grid
    /// rather than being dropped.
    init(_ attendance: ChallengeAttendance) {
        let start = attendance.start
        let end = attendance.end < start ? start : attendance.end
        var byDate: [String: Int] = [:]
        var busiest = 0
        var first = start
        var last = end
        for day in attendance.days where day.sessionCount > 0 {
            byDate[day.date] = day.sessionCount
            busiest = max(busiest, day.sessionCount)
            if day.date < first { first = day.date }
            if day.date > last { last = day.date }
        }
        let scale = Double(max(busiest, Self.intensityScaleFloor))
        let today = attendance.today

        func cell(_ date: String) -> ChallengeCalendarCell {
            let attended = byDate[date] ?? 0
            return ChallengeCalendarCell(
                date: date,
                dayOfMonth: Int(date.suffix(2)) ?? 0,
                sessionCount: attended,
                inWindow: date >= start && date <= end,
                upcoming: date > today,
                isToday: date == today,
                intensity: attended == 0 ? nil : min(Double(attended) / scale, 1)
            )
        }

        let days = DayKey.inclusiveCount(first, last)
        activeDayCount = byDate.count
        if days > Self.maxWeeksDays, days <= Self.maxMonthsDays {
            density = .months
            weeks = []
            months = DayKey.months(first, last).map { year, month in
                ChallengeCalendarMonth(
                    year: year,
                    month: month,
                    cells: DayKey.monthCells(year: year, month: month).map { $0.map(cell) }
                )
            }
        } else {
            density = days <= Self.maxWeeksDays ? .weeks : .year
            months = []
            weeks = DayKey.weeks(first, last).map { $0.map(cell) }
        }
    }
}

/// `YYYY-MM-DD` arithmetic on a UTC Gregorian calendar, so a business's day
/// is never moved by the viewer's zone.
enum DayKey {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func adding(_ days: Int, to key: String) -> String {
        guard let date = date(key), let moved = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return self.key(moved)
    }

    static func inclusiveCount(_ start: String, _ end: String) -> Int {
        guard let from = date(start), let to = date(end) else { return 0 }
        let span = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        return span < 0 ? 0 : span + 1
    }

    /// 0 for a Monday through 6 for a Sunday.
    static func weekdayIndex(_ key: String) -> Int {
        guard let date = date(key) else { return 0 }
        return (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// Monday-first weeks covering `start` through `end`.
    static func weeks(_ start: String, _ end: String) -> [[String]] {
        let monday = adding(-weekdayIndex(start), to: start)
        let sunday = adding(6 - weekdayIndex(end), to: end)
        var days: [String] = []
        var day = monday
        while day <= sunday {
            days.append(day)
            day = adding(1, to: day)
        }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
    }

    /// Every (year, 1-based month) that `start` through `end` touches.
    static func months(_ start: String, _ end: String) -> [(Int, Int)] {
        guard let first = date(start), let last = date(end) else { return [] }
        var parts = calendar.dateComponents([.year, .month], from: first)
        let stop = calendar.dateComponents([.year, .month], from: last)
        var result: [(Int, Int)] = []
        while let year = parts.year, let month = parts.month,
              (year, month) <= (stop.year ?? 0, stop.month ?? 0) {
            result.append((year, month))
            parts = month == 12 ? DateComponents(year: year + 1, month: 1) : DateComponents(year: year, month: month + 1)
        }
        return result
    }

    /// A month's keys, led by blanks up to its Monday-first weekday.
    static func monthCells(year: Int, month: Int) -> [String?] {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first)
        else { return [] }
        let leading = weekdayIndex(key(first))
        return Array(repeating: nil, count: leading)
            + range.map { String(format: "%04d-%02d-%02d", year, month, $0) }
    }
}

/// The "Your classes" section of a challenge's page: the member's days over
/// the challenge's window, in the challenge's own colours. Draws nothing when
/// nothing has been attended — an empty grid says only what the page already
/// says, and says it accusingly.
struct ChallengeAttendanceSection: View {
    let attendance: ChallengeAttendance
    let appearance: ChallengeAppearance

    @Environment(\.businessVocabulary) private var vocabulary

    var body: some View {
        let layout = ChallengeCalendarLayout(attendance)
        if layout.activeDayCount > 0 {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                SectionHeader(
                    L10n.Challenges.calendarHeading(vocabulary),
                    subtitle: L10n.Challenges.calendarCaption(days: layout.activeDayCount)
                )
                ChallengeAttendanceCalendar(layout: layout, attendance: attendance, appearance: appearance)
                    .sessionsCardSurface()
            }
        }
    }
}

/// The grid itself, at whichever density the window calls for.
struct ChallengeAttendanceCalendar: View {
    let layout: ChallengeCalendarLayout
    let attendance: ChallengeAttendance
    let appearance: ChallengeAppearance

    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.self) private var environment

    /// Seven narrow weekday letters, Monday first, in the viewer's language.
    private var weekdays: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        return Array(symbols[1...] + symbols[..<1])
    }

    var body: some View {
        Group {
            switch layout.density {
            case .weeks:
                grid(layout.weeks.flatMap { $0 }.map(Optional.some), compact: false)
            case .months:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: SessionsSpacing.lg, alignment: .top)],
                          alignment: .leading,
                          spacing: SessionsSpacing.lg) {
                    ForEach(layout.months, id: \.self) { month in
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            Text(monthLabel(month))
                                .font(SessionsTypography.caption.weight(.semibold))
                                .foregroundStyle(Color.sessionsSubduedText)
                                .accessibilityHidden(true)
                            grid(month.cells, compact: true)
                        }
                        // One container per month, named for it, so VoiceOver
                        // reads a month's days together and the rotor steps by month.
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(monthLabel(month))
                    }
                }
            case .year:
                yearBlock
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Challenges.calendarHeading(vocabulary))
    }

    private func grid(_ cells: [ChallengeCalendarCell?], compact: Bool) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: compact ? 2 : 4), count: 7)
        return LazyVGrid(columns: columns, spacing: compact ? 2 : 4) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, weekday in
                Text(weekday)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityHidden(true)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                if let cell {
                    day(cell, compact: compact)
                } else {
                    Color.clear.frame(height: 1).accessibilityHidden(true)
                }
            }
        }
    }

    /// A day cell's corner: the brand's capped `xs` step (6 pt by default, 4 in
    /// the compact month), so a square brand squares the grid and a soft one
    /// never turns it into circles — the web's
    /// `min(var(--qui-radius-sm), 0.375rem)`.
    private func dayRadius(compact: Bool) -> CGFloat {
        compact ? brand.radii.nested.xs * 2 / 3 : brand.radii.nested.xs
    }

    private func day(_ cell: ChallengeCalendarCell, compact: Bool) -> some View {
        let fill = fill(cell)
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: dayRadius(compact: compact), style: .continuous)
                .fill(fill ?? .clear)
            Text("\(cell.dayOfMonth)")
                .font(compact ? .caption2 : .footnote)
                .fontWeight(cell.attended ? .semibold : .regular)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(ink(cell, fill: fill))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, cell.sessionCount > 1 ? (compact ? 3 : 5) : 0)
            if cell.sessionCount > 1 {
                HStack(spacing: 2) {
                    ForEach(0..<min(cell.sessionCount, 4), id: \.self) { _ in
                        Circle().frame(width: compact ? 2.5 : 3.5, height: compact ? 2.5 : 3.5)
                    }
                }
                .foregroundStyle(ink(cell, fill: fill))
                .padding(.bottom, compact ? 2 : 4)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            if cell.isToday {
                RoundedRectangle(cornerRadius: dayRadius(compact: compact), style: .continuous)
                    .strokeBorder(brand.surfacePrimaryText.opacity(0.3), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cell.attended ? dayLabel(cell) : "")
        .accessibilityAddTraits(cell.attended ? .isImage : [])
        .accessibilityHidden(!cell.attended)
    }

    /// Weeks across, weekdays down, colour only — the contribution block.
    private var yearBlock: some View {
        let size: CGFloat = 11
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 3) {
                VStack(spacing: 3) {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { index, weekday in
                        Text(index % 2 == 0 ? weekday : "")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(Color.sessionsSubduedText)
                            .frame(width: size, height: size)
                    }
                }
                .accessibilityHidden(true)
                ForEach(Array(layout.weeks.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: 3) {
                        ForEach(week, id: \.date) { cell in
                            RoundedRectangle(cornerRadius: brand.radii.nested.xs / 3, style: .continuous)
                                .fill(fill(cell) ?? .clear)
                                .frame(width: size, height: size)
                                .overlay {
                                    if cell.isToday {
                                        RoundedRectangle(cornerRadius: brand.radii.nested.xs / 3, style: .continuous)
                                            .strokeBorder(brand.surfacePrimaryText.opacity(0.3), lineWidth: 1)
                                    }
                                }
                                .accessibilityLabel(cell.attended ? dayLabel(cell) : "")
                                .accessibilityAddTraits(cell.attended ? .isImage : [])
                                .accessibilityHidden(!cell.attended)
                        }
                    }
                    // Week by week, as the eye reads the block — not every Monday first.
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .defaultScrollAnchor(.trailing)
    }

    // MARK: Colour

    /// The step's fill: the challenge's accent leaning towards its second
    /// colour as it climbs, mixed into the card surface by the step's
    /// strength — the web's `color-mix` ramp. Paper for an empty day in the
    /// window; nothing for padding days.
    private func fill(_ cell: ChallengeCalendarCell) -> Color? {
        guard let step = cell.step else {
            guard cell.inWindow else { return nil }
            return brand.surfacePrimaryText.opacity(cell.upcoming && layout.density == .year ? 0.03 : 0.06)
        }
        let strengths = [0.28, 0.42, 0.58, 0.74, 0.88, 1.0]
        let leans = [0.0, 0.10, 0.25, 0.45, 0.70, 1.0]
        let accent = appearance.accent ?? brand.accentColor
        let tint = accent.mix(with: appearance.secondary ?? accent, by: leans[step], in: .perceptual)
        return brand.surfacePrimaryBackground.mix(with: tint, by: strengths[step], in: .perceptual)
    }

    /// Near-white on a deep fill, near-black on a light one (the web solves
    /// it from the fill's lightness); faint for days outside or still to come.
    private func ink(_ cell: ChallengeCalendarCell, fill: Color?) -> Color {
        guard cell.attended, let fill else {
            if !cell.inWindow { return brand.surfacePrimaryText.opacity(0.18) }
            if cell.upcoming { return brand.surfacePrimaryText.opacity(0.3) }
            return brand.surfacePrimaryText.opacity(0.7)
        }
        let resolved = fill.resolve(in: environment)
        let luminance = 0.2126 * Double(resolved.linearRed)
            + 0.7152 * Double(resolved.linearGreen)
            + 0.0722 * Double(resolved.linearBlue)
        // Black and white contrast equally at L ≈ 0.179; take whichever wins.
        return luminance < 0.179 ? Color.white : Color.black.opacity(0.88)
    }

    // MARK: Copy

    /// "Tue, Sep 22 — 2 classes".
    private func dayLabel(_ cell: ChallengeCalendarCell) -> String {
        let date = DayKey.date(cell.date).map {
            $0.formatted(Date.FormatStyle(date: .omitted, time: .omitted, timeZone: DayKey.calendar.timeZone)
                .weekday(.abbreviated).month(.abbreviated).day())
        } ?? cell.date
        let label = L10n.Challenges.calendarDay(vocabulary, date: date, count: cell.sessionCount)
        return cell.isToday ? L10n.Challenges.calendarToday(label) : label
    }

    /// "September", or "September 2027" when the window crosses a year.
    private func monthLabel(_ month: ChallengeCalendarMonth) -> String {
        guard let date = DayKey.calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1)) else {
            return ""
        }
        let spansYears = attendance.start.prefix(4) != attendance.end.prefix(4)
        var style = Date.FormatStyle(date: .omitted, time: .omitted, timeZone: DayKey.calendar.timeZone).month(.wide)
        if spansYears { style = style.year() }
        return date.formatted(style)
    }
}
