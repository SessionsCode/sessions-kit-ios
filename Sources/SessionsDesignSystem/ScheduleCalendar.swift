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

/// A person's bookings on a week or a month: a strip or grid of days marked
/// where something is booked, with the bookings themselves beneath — the
/// week's, grouped by day, or the picked day's. `row` draws one booking, so
/// each app keeps its own card.
public struct ScheduleCalendar<Item: Identifiable, Row: View>: View {
    private let mode: ScheduleViewMode
    private let items: [Item]
    private let date: (Item) -> Date?
    private let row: (Item) -> Row

    @Environment(\.brandTheme) private var brand
    @Environment(\.calendar) private var calendar
    /// A day inside the week or month on screen.
    @State private var anchor = Date.now
    /// The month's picked day; nil shows the next booked day (see
    /// `selectedDay`).
    @State private var picked: Date?

    public init(
        mode: ScheduleViewMode,
        items: [Item],
        date: @escaping (Item) -> Date?,
        @ViewBuilder row: @escaping (Item) -> Row
    ) {
        self.mode = mode
        self.items = items
        self.date = date
        self.row = row
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            header
            if mode == .month {
                monthGrid
                dayList(selectedDay)
            } else {
                weekStrip
                weekList
            }
        }
        .sessionsAnimation(value: anchor)
        .sessionsAnimation(value: picked)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Text(periodTitle)
                .font(SessionsTypography.sectionTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .contentTransition(.numericText())
            Spacer(minLength: SessionsSpacing.sm)
            step(-1, systemImage: "chevron.left", label: mode == .month ? "schedule.previousMonth" : "schedule.previousWeek")
            step(1, systemImage: "chevron.right", label: mode == .month ? "schedule.nextMonth" : "schedule.nextWeek")
        }
    }

    private func step(_ direction: Int, systemImage: String, label: String) -> some View {
        Button {
            let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
            anchor = calendar.date(byAdding: unit, value: direction, to: anchor) ?? anchor
            picked = nil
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

    private var periodTitle: String {
        if mode == .month {
            return anchor.formatted(.dateTime.month(.wide).year())
        }
        let days = weekDays
        guard let first = days.first, let last = days.last else { return "" }
        return "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day()))"
    }

    // MARK: Days

    /// Bookings by the start of their day.
    private var byDay: [Date: [Item]] {
        var result: [Date: [Item]] = [:]
        for item in items {
            guard let start = date(item) else { continue }
            result[calendar.startOfDay(for: start), default: []].append(item)
        }
        return result
    }

    private var weekDays: [Date] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: anchor) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
    }

    private var monthDays: [Date] {
        guard let month = calendar.dateInterval(of: .month, for: anchor),
              let count = calendar.range(of: .day, in: .month, for: anchor)?.count
        else { return [] }
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }

    private var selectedDay: Date {
        if let picked { return picked }
        let days = monthDays
        let booked = byDay
        // Today when something's booked on it; else the month's next booked
        // day from today (or from its first day, in another month); else today.
        let today = days.firstIndex { calendar.isDateInToday($0) }
        let from = today ?? 0
        if let next = days[from...].first(where: { booked[$0] != nil }) { return next }
        if let today { return days[today] }
        return days.first { booked[$0] != nil } ?? days.first ?? calendar.startOfDay(for: anchor)
    }

    // MARK: Week

    private var weekStrip: some View {
        let booked = byDay
        return HStack(spacing: SessionsSpacing.xs) {
            ForEach(weekDays, id: \.self) { day in
                dayCell(day, hasBookings: booked[day] != nil, selected: false, showsWeekday: true)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var weekList: some View {
        let booked = byDay
        let days = weekDays.filter { booked[$0] != nil }
        if days.isEmpty {
            emptyLine(L10n.string("schedule.week.empty"))
        } else {
            VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                ForEach(days, id: \.self) { day in
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        dayHeading(day)
                        ForEach(booked[day] ?? []) { item in row(item) }
                    }
                }
            }
        }
    }

    // MARK: Month

    private var monthGrid: some View {
        let booked = byDay
        let days = monthDays
        let lead = days.first.map { (calendar.component(.weekday, from: $0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let columns = Array(repeating: GridItem(.flexible(), spacing: SessionsSpacing.xs), count: 7)
        let symbols = rotatedWeekdaySymbols
        return VStack(spacing: SessionsSpacing.xs) {
            HStack(spacing: SessionsSpacing.xs) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(SessionsTypography.captionSmall.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: SessionsSpacing.xs) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 44) }
                ForEach(days, id: \.self) { day in
                    Button {
                        picked = day
                    } label: {
                        dayCell(
                            day,
                            hasBookings: booked[day] != nil,
                            selected: calendar.isDate(day, inSameDayAs: selectedDay),
                            showsWeekday: false
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// The calendar's very-short weekday symbols, starting on its first weekday.
    private var rotatedWeekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = max(0, calendar.firstWeekday - 1)
        return Array(symbols[start...] + symbols[..<start])
    }

    @ViewBuilder
    private func dayList(_ day: Date) -> some View {
        let items = byDay[day] ?? []
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            dayHeading(day)
            if items.isEmpty {
                emptyLine(L10n.string("schedule.day.empty"))
            } else {
                ForEach(items) { item in row(item) }
            }
        }
    }

    // MARK: Parts

    private func dayCell(_ day: Date, hasBookings: Bool, selected: Bool, showsWeekday: Bool) -> some View {
        let today = calendar.isDateInToday(day)
        return VStack(spacing: 2) {
            if showsWeekday {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(SessionsTypography.captionSmall)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Text(day.formatted(.dateTime.day()))
                .font(SessionsTypography.rowTitle.weight(today || selected ? .semibold : .regular))
                .foregroundStyle(selected ? brand.accentOnColor : (today ? brand.accentTextColor : brand.surfacePrimaryText))
            Circle()
                .fill(selected ? brand.accentOnColor : brand.accentColor)
                .frame(width: 5, height: 5)
                .opacity(hasBookings ? 1 : 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.vertical, SessionsSpacing.xs)
        .background(
            selected ? brand.accentColor : Color.clear,
            in: RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(hasBookings ? L10n.string("schedule.day.booked") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dayHeading(_ day: Date) -> some View {
        Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(brand.surfacePrimaryText)
            .accessibilityAddTraits(.isHeader)
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(Color.sessionsSubduedText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SessionsSpacing.lg)
            .sessionsCardSurface(padding: 0)
    }
}
