import SwiftUI

/// How a person's schedule lays out its bookings — the web account
/// schedule's List / Week / Month switch.
public enum ScheduleViewMode: String, CaseIterable, Identifiable, Sendable {
    case list
    case week
    case month

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .list: L10n.string("schedule.mode.list")
        case .week: L10n.string("schedule.mode.week")
        case .month: L10n.string("schedule.mode.month")
        }
    }
}

/// A schedule's controls in one compact row: how it's laid out, then its
/// filters, as chips. New filters join the strip as more chips; it scrolls
/// sideways when they outgrow the width.
public struct ScheduleFilterBar<Filters: View>: View {
    @Binding private var mode: ScheduleViewMode
    private let filters: Filters

    public init(mode: Binding<ScheduleViewMode>, @ViewBuilder filters: () -> Filters) {
        _mode = mode
        self.filters = filters()
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: SessionsSpacing.sm) {
                Menu {
                    Picker(L10n.string("schedule.mode.label"), selection: $mode) {
                        ForEach(ScheduleViewMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                } label: {
                    ScheduleChipLabel(title: mode.title, systemImage: mode.systemImage, isOn: false, showsChevron: true)
                }
                .accessibilityLabel(L10n.string("schedule.mode.label"))
                .accessibilityValue(mode.title)
                filters
            }
            .padding(.vertical, 1)
        }
        .scrollClipDisabled()
    }
}

/// List, Week or Month, from the bar: the schedule's layout, on its own
/// where search and filters live elsewhere (the app's search tab).
public struct ScheduleLayoutMenu: View {
    @Binding private var mode: ScheduleViewMode

    public init(mode: Binding<ScheduleViewMode>) {
        _mode = mode
    }

    public var body: some View {
        Menu {
            Picker(L10n.string("schedule.mode.label"), selection: $mode) {
                ForEach(ScheduleViewMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            }
        } label: {
            Label(L10n.string("schedule.mode.label"), systemImage: mode.systemImage)
        }
        .accessibilityValue(mode.title)
    }
}

public extension ScheduleFilterBar where Filters == EmptyView {
    init(mode: Binding<ScheduleViewMode>) {
        self.init(mode: mode) { EmptyView() }
    }
}

public extension ScheduleViewMode {
    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .week: "calendar.day.timeline.left"
        case .month: "calendar"
        }
    }
}

/// One filter in a ``ScheduleFilterBar``: a chip that's filled while on.
/// `count` badges a chip that stands for several choices (Filters · 2).
public struct ScheduleFilterChip: View {
    private let title: String
    private let systemImage: String?
    private let isOn: Bool
    private let showsChevron: Bool
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, isOn: Bool, showsChevron: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isOn = isOn
        self.showsChevron = showsChevron
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            ScheduleChipLabel(title: title, systemImage: systemImage, isOn: isOn, showsChevron: showsChevron)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ScheduleChipLabel: View {
    let title: String
    let systemImage: String?
    let isOn: Bool
    let showsChevron: Bool
    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(spacing: SessionsSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(SessionsTypography.caption.weight(.semibold))
            }
            Text(title)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(SessionsTypography.captionSmall.weight(.bold))
            }
        }
        .font(SessionsTypography.rowSubtitle.weight(.semibold))
        .foregroundStyle(isOn ? brand.accentOnColor : brand.surfacePrimaryText)
        .padding(.horizontal, SessionsSpacing.md)
        .frame(minHeight: 36)
        .background(isOn ? brand.accentColor : brand.surfacePrimaryBackground, in: Capsule())
        .overlay {
            if !isOn {
                Capsule().stroke(brand.surfacePrimaryBorder, lineWidth: 0.5)
            }
        }
        .contentShape(Capsule())
    }
}


/// A schedule on a week or a month, laid out as the web's Schedule card: a
/// header that names the picked day with arrows either side, a strip of the
/// week's days (or the month's grid) with how many sessions fall on each,
/// the picked day ringed in the accent, then that day's sessions, and the
/// weeks either side at the foot. The header and strip are a section header,
/// so in a `LazyVStack(pinnedViews: .sectionHeaders)` they stay under the bar
/// while the day's sessions scroll. `day` draws one day's items as the host
/// lays a day out (the schedule's divided day card).
public struct ScheduleCalendar<Item: Identifiable, DayContent: View>: View {
    private let mode: ScheduleViewMode
    private let items: [Item]
    private let date: (Item) -> Date?
    private let emptyDay: String
    private let pageBackground: Color?
    private let day: ([Item]) -> DayContent

    @Environment(\.brandTheme) private var brand
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A day's circle grows with Dynamic Type, up to what seven columns
    /// hold; past that its number shrinks to fit rather than truncating.
    @ScaledMetric(relativeTo: .body) private var scaledDayCircle: CGFloat = 32
    private var dayCircle: CGFloat { min(scaledDayCircle, 44) }
    /// The picked day; nil picks one (see `selectedDay`).
    @State private var picked: Date?
    /// A day in the week or month on screen, once the arrows have moved it.
    @State private var anchor: Date?
    /// Which way the last step went, so the strip slides that way.
    @State private var direction: Int = 1

    /// - Parameter emptyDay: what a picked day with nothing on it says.
    /// - Parameter pageBackground: the page's own colour behind the pinned
    ///   header, when it isn't the brand's secondary surface (Go's Schedule).
    public init(
        mode: ScheduleViewMode,
        items: [Item],
        date: @escaping (Item) -> Date?,
        emptyDay: String? = nil,
        pageBackground: Color? = nil,
        @ViewBuilder day: @escaping ([Item]) -> DayContent
    ) {
        self.mode = mode
        self.items = items
        self.date = date
        self.emptyDay = emptyDay ?? L10n.string("schedule.day.empty")
        self.pageBackground = pageBackground
        self.day = day
    }

    public var body: some View {
        // Week pins its short header (the day strip) while the day's
        // sessions scroll; Month is one card — title, weekdays and grid —
        // too tall to pin, scrolling with the page.
        if mode == .month {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                header
                dayList
                footer
            }
            .sessionsAnimation(value: selectedDay)
        } else {
            Section {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    dayList
                    footer
                }
                .padding(.top, SessionsSpacing.md)
                .sessionsAnimation(value: selectedDay)
            } header: {
                header
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: SessionsSpacing.xs) {
                step(-1, systemImage: "chevron.left", label: mode == .month ? "schedule.previousMonth" : "schedule.previousWeek")
                Text(ScheduleWeekTitle.headingCase(mode == .month ? currentAnchor.formatted(.dateTime.month(.wide).year()) : selectedDay.formatted(.dateTime.weekday(.abbreviated).month(.wide).day())))
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                step(1, systemImage: "chevron.right", label: mode == .month ? "schedule.nextMonth" : "schedule.nextWeek")
                Spacer(minLength: 0)
                if !isShowingToday {
                    Button(L10n.string("schedule.today")) {
                        direction = (anchor ?? .now) > .now ? -1 : 1
                        anchor = nil
                        picked = calendar.startOfDay(for: .now)
                    }
                    .font(SessionsTypography.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(brand.accentTextColor)
                    .padding(.horizontal, SessionsSpacing.md)
                    .frame(minHeight: 32)
                    .background(brand.accentColor.opacity(0.12), in: Capsule())
                    // The capsule stays small; the finger gets the full 44.
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, SessionsSpacing.sm)
            if mode == .month {
                weekdaySymbols
                    .padding(.horizontal, SessionsSpacing.md)
                monthGrid
                    .padding(.horizontal, SessionsSpacing.xs)
                    .padding(.bottom, SessionsSpacing.sm)
            } else {
                weekStrip
                    .padding(.horizontal, SessionsSpacing.sm)
                    .padding(.bottom, SessionsSpacing.xs)
            }
        }
        .background {
            // The card the web draws the calendar on, solid under the bar so
            // the day's rows pass beneath it.
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .fill(brand.surfacePrimaryBackground)
                .overlay {
                    RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                        .strokeBorder(brand.surfacePrimaryBorder, lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        }
        .padding(.vertical, SessionsSpacing.xs)
        // The page's colour, a little taller upward: pinned, it covers a
        // search drawer's clear strip so no row shows above the strip.
        .background((pageBackground ?? brand.surfaceSecondaryBackground).padding(.top, -12))
        .sessionsAnimation(value: isShowingToday)
    }

    private func step(_ by: Int, systemImage: String, label: String) -> some View {
        Button {
            move(by)
        } label: {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(brand.accentTextColor)
        .accessibilityLabel(L10n.string(forKey: label))
    }

    /// A week (or a month) on, keeping the weekday picked.
    private func move(_ by: Int) {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        direction = by
        let next = calendar.date(byAdding: unit, value: by, to: selectedDay) ?? selectedDay
        withAnimation(reduceMotion ? nil : .snappy) {
            anchor = next
            picked = mode == .month ? nil : next
        }
    }

    private var isShowingToday: Bool {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        return calendar.isDate(currentAnchor, equalTo: .now, toGranularity: unit)
            && (mode == .month || calendar.isDateInToday(selectedDay) || byDay[calendar.startOfDay(for: .now)] == nil)
    }

    // MARK: Days

    private var currentAnchor: Date { anchor ?? picked ?? .now }

    /// Items by the start of their day.
    private var byDay: [Date: [Item]] {
        var result: [Date: [Item]] = [:]
        for item in items {
            guard let start = date(item) else { continue }
            result[calendar.startOfDay(for: start), default: []].append(item)
        }
        return result
    }

    private var weekDays: [Date] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: currentAnchor) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
    }

    private var monthDays: [Date] {
        guard let month = calendar.dateInterval(of: .month, for: currentAnchor),
              let count = calendar.range(of: .day, in: .month, for: currentAnchor)?.count
        else { return [] }
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }

    /// The picked day; else, in the period on screen, today when anything is
    /// on it, the next day with something on from today (or from the
    /// period's start), and today or the period's first day when nothing is.
    private var selectedDay: Date {
        if let picked { return calendar.startOfDay(for: picked) }
        let days = mode == .month ? monthDays : weekDays
        let booked = byDay
        let today = days.firstIndex { calendar.isDateInToday($0) }
        let from = today ?? 0
        if from < days.count, let next = days[from...].first(where: { booked[$0] != nil }) { return next }
        if let today { return days[today] }
        return days.first { booked[$0] != nil } ?? days.first ?? calendar.startOfDay(for: currentAnchor)
    }

    // MARK: Week strip

    private var weekStrip: some View {
        let booked = byDay
        return HStack(spacing: 0) {
            ForEach(weekDays, id: \.self) { day in
                Button {
                    picked = day
                } label: {
                    weekCell(day, count: booked[day]?.count ?? 0)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .id(weekDays.first)
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: direction > 0 ? .leading : .trailing).combined(with: .opacity)
        ))
    }

    private func weekCell(_ day: Date, count: Int) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selectedDay)
        let today = calendar.isDateInToday(day)
        return VStack(spacing: SessionsSpacing.xs) {
            Text(Self.caps(day.formatted(.dateTime.weekday(.abbreviated))))
                .font(SessionsTypography.captionSmall.weight(.semibold))
                .foregroundStyle(selected ? brand.surfacePrimaryText : Color.sessionsSubduedText)
            Text(day.formatted(.dateTime.day()))
                .font(SessionsTypography.rowTitle.weight(selected || today ? .bold : .medium).monospacedDigit())
                .foregroundStyle(selected ? brand.accentOnColor : (today ? brand.accentTextColor : brand.surfacePrimaryText))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: dayCircle, height: dayCircle)
                .background {
                    Circle()
                        .fill(selected ? brand.accentColor : Color.clear)
                        .overlay { if today && !selected { Circle().strokeBorder(brand.accentColor, lineWidth: 1.5) } }
                }
            countBadge(count, selected: selected)
            // The web's underline under the picked day.
            Capsule()
                .fill(brand.accentColor)
                .frame(width: 28, height: 3)
                .opacity(selected ? 1 : 0)
        }
        .padding(.top, SessionsSpacing.xs)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(count > 0 ? L10n.format("schedule.day.count %lld", count) : "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// How many sessions fall on a day: a small number in a capsule, a quiet
    /// dot's place held when there are none so the strip never jumps.
    private func countBadge(_ count: Int, selected: Bool) -> some View {
        Text(count, format: .number)
            .font(SessionsTypography.captionSmall.weight(.bold).monospacedDigit())
            .foregroundStyle(selected ? brand.accentTextColor : Color.sessionsSubduedText)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 14)
            .background(
                (selected ? brand.accentColor.opacity(0.16) : brand.surfacePrimaryText.opacity(0.08)),
                in: Capsule()
            )
            .opacity(count > 0 ? 1 : 0)
    }

    /// A short weekday for a narrow column, in capitals, without the
    /// trailing dot French and Spanish put on it ("LUN", not "LUN.").
    static func caps(_ name: String) -> String {
        var trimmed = name
        while trimmed.hasSuffix(".") { trimmed.removeLast() }
        return trimmed.uppercased(with: .current)
    }

    // MARK: Month

    private var weekdaySymbols: some View {
        let symbols = rotatedWeekdaySymbols
        return HStack(spacing: SessionsSpacing.xs) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(Self.caps(symbol))
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var monthGrid: some View {
        let booked = byDay
        let days = monthDays
        let lead = days.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let columns = Array(repeating: GridItem(.flexible(), spacing: SessionsSpacing.xs), count: 7)
        return LazyVGrid(columns: columns, spacing: SessionsSpacing.xs) {
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 52) }
            ForEach(days, id: \.self) { day in
                Button {
                    picked = day
                } label: {
                    monthCell(day, count: booked[day]?.count ?? 0)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, SessionsSpacing.xs)
        .padding(.top, SessionsSpacing.xs)
        .id(days.first)
        .transition(.opacity)
    }

    private func monthCell(_ day: Date, count: Int) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selectedDay)
        let today = calendar.isDateInToday(day)
        let past = day < calendar.startOfDay(for: .now)
        return VStack(spacing: 3) {
            Text(day.formatted(.dateTime.day()))
                .font(SessionsTypography.rowTitle.weight(selected || today ? .bold : .regular).monospacedDigit())
                .foregroundStyle(selected ? brand.accentOnColor : (today ? brand.accentTextColor : brand.surfacePrimaryText))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: dayCircle, height: dayCircle)
                .background {
                    Circle()
                        .fill(selected ? brand.accentColor : Color.clear)
                        .overlay { if today && !selected { Circle().strokeBorder(brand.accentColor, lineWidth: 1.5) } }
                }
            countBadge(count, selected: selected)
        }
        .opacity(past && !selected ? 0.55 : 1)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(count > 0 ? L10n.format("schedule.day.count %lld", count) : "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// The calendar's very-short weekday symbols, starting on its first weekday.
    private var rotatedWeekdaySymbols: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let start = max(0, calendar.firstWeekday - 1)
        return Array(symbols[start...] + symbols[..<start])
    }

    // MARK: Day

    @ViewBuilder
    private var dayList: some View {
        let items = byDay[selectedDay] ?? []
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if mode == .month {
                ScheduleWeekDayHeading(selectedDay)
            }
            if items.isEmpty {
                Text(emptyDay)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, SessionsSpacing.xl)
                    .sessionsCardSurface(padding: 0)
            } else {
                day(items)
            }
        }
        .id(selectedDay)
        .transition(.opacity)
    }

    // MARK: Footer

    /// The weeks (or months) either side, as the web's card foot: a capsule
    /// each, naming where it goes.
    private var footer: some View {
        HStack {
            footerStep(-1)
            Spacer(minLength: SessionsSpacing.sm)
            footerStep(1)
        }
    }

    private func footerStep(_ by: Int) -> some View {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        let target = calendar.date(byAdding: unit, value: by, to: currentAnchor) ?? currentAnchor
        let title: String
        if mode == .month {
            title = target.formatted(.dateTime.month(.abbreviated).year())
        } else {
            let start = calendar.dateInterval(of: .weekOfYear, for: target)?.start ?? target
            title = ScheduleWeekTitle.range(for: start, calendar: calendar)
        }
        return Button {
            move(by)
        } label: {
            HStack(spacing: SessionsSpacing.xs) {
                if by < 0 { Image(systemName: "chevron.left").font(.caption.weight(.bold)) }
                Text(title).font(SessionsTypography.caption.weight(.semibold))
                if by > 0 { Image(systemName: "chevron.right").font(.caption.weight(.bold)) }
            }
            .foregroundStyle(brand.surfacePrimaryText)
            .padding(.horizontal, SessionsSpacing.md)
            .frame(minHeight: 44)
            .background(brand.surfacePrimaryBackground, in: Capsule())
            .overlay { Capsule().strokeBorder(brand.surfacePrimaryBorder, lineWidth: 0.5) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.string(forKey: by < 0
            ? (mode == .month ? "schedule.previousMonth" : "schedule.previousWeek")
            : (mode == .month ? "schedule.nextMonth" : "schedule.nextWeek")))
        .accessibilityValue(title)
    }
}

/// List, Week or Month, for a schedule's bar: a menu whose button shows the
/// layout on screen — the web's view switch beside its Filter button.
public struct ScheduleViewModeMenu: View {
    @Binding private var mode: ScheduleViewMode

    public init(mode: Binding<ScheduleViewMode>) {
        _mode = mode
    }

    public var body: some View {
        Menu {
            Picker(L10n.string("schedule.mode.label"), selection: $mode) {
                ForEach(ScheduleViewMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            }
        } label: {
            Label(mode.title, systemImage: mode.systemImage)
        }
        .accessibilityLabel(L10n.string("schedule.mode.label"))
        .accessibilityValue(mode.title)
    }
}
