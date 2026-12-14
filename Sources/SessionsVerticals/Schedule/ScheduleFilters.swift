import SwiftUI
import SessionsDesignSystem

/// Client-side schedule filters mirroring the web schedule's filter menu:
/// location, activity, staff, time of day and the viewer's own bookings.
/// Empty sets (and `.any`) mean "no filter".
public struct ScheduleFilters: Equatable, Sendable {
    /// Whose sessions, by business name — the viewer's own schedule across
    /// businesses (Go's Schedule tab).
    public var businesses: Set<String> = []
    public var locations: Set<String> = []
    public var activities: Set<String> = []
    public var staff: Set<String> = []
    public var times: Set<ScheduleTimeOfDay> = []
    public var booking: ScheduleBookingFilter = .any

    public init() {}

    public var isActive: Bool { count > 0 }

    public var count: Int {
        businesses.count + locations.count + activities.count + staff.count + times.count + (booking == .any ? 0 : 1)
    }

    /// Whether `row` passes the filters. The location facet keys on names;
    /// on per-location pages the header's place switcher filters by id
    /// instead (`PublicLocationPages.scheduleShows`), and the facet is hidden.
    public func matches(_ row: ScheduleSession) -> Bool {
        matches(
            activity: row.activityName,
            instructors: row.instructorNames,
            location: row.locationName,
            start: row.startAt.date,
            isBooked: row.booking == .confirmed
        )
    }

    /// Whether a row with these facts passes the filters — the one test the
    /// business's Schedule and the viewer's own schedule both use.
    public func matches(
        activity: String?,
        instructors: [String],
        location: String?,
        start: Date?,
        isBooked: Bool,
        business: String? = nil
    ) -> Bool {
        let businessOK = businesses.isEmpty || (business.map(businesses.contains) ?? false)
        let locationOK = locations.isEmpty || (location.map(locations.contains) ?? false)
        let activityOK = activities.isEmpty || (activity.map(activities.contains) ?? false)
        let staffOK = staff.isEmpty || instructors.contains(where: staff.contains)
        let timeOK = times.isEmpty || (start.map { times.contains(ScheduleTimeOfDay(of: $0)) } ?? false)
        let bookingOK = switch booking {
        case .any: true
        case .booked: isBooked
        case .notBooked: !isBooked
        }
        return businessOK && locationOK && activityOK && staffOK && timeOK && bookingOK
    }

    /// Whether `query` names the class or one of its instructors, ignoring
    /// case and accents — the schedule's search box. A blank query matches.
    public static func searchMatches(_ query: String, title: String, activity: String?, instructors: [String]) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let haystacks = [title, activity ?? ""] + instructors
        return haystacks.contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Whether `query` names `row`'s class or one of its instructors.
    public static func searchMatches(_ query: String, _ row: ScheduleSession) -> Bool {
        searchMatches(query, title: row.title, activity: row.activityName, instructors: row.instructorNames)
    }

    /// A staff filter option carrying enough to render an avatar.
    public struct StaffOption: Identifiable, Hashable, Sendable {
        public let name: String
        public let avatarURL: URL?
        public let thumbHash: String?
        public var id: String { name }

        public init(name: String, avatarURL: URL?, thumbHash: String?) {
            self.name = name
            self.avatarURL = avatarURL
            self.thumbHash = thumbHash
        }
    }

    /// A business filter option, with its mark.
    public struct BusinessOption: Identifiable, Hashable, Sendable {
        public let name: String
        public let iconURL: URL?
        public let thumbHash: String?
        public var id: String { name }

        public init(name: String, iconURL: URL?, thumbHash: String?) {
            self.name = name
            self.iconURL = iconURL
            self.thumbHash = thumbHash
        }
    }

    /// Available options derived from the currently loaded sessions.
    public struct Options: Sendable {
        public let businesses: [BusinessOption]
        public let locations: [String]
        public let activities: [String]
        public let staff: [StaffOption]

        public init(locations: [String], activities: [String], staff: [StaffOption], businesses: [BusinessOption] = []) {
            self.businesses = businesses
            self.locations = locations
            self.activities = activities
            self.staff = staff
        }

        /// The options `rows` offer. `includeLocations` is off on per-location
        /// pages, where the place switcher owns location.
        public init(rows: [ScheduleSession], includeLocations: Bool) {
            self.init(
                activities: rows.map(\.activityName),
                instructors: rows.flatMap(\.instructors),
                locations: includeLocations ? rows.map(\.locationName) : []
            )
        }

        /// The options a list's activities, instructors and places offer:
        /// each name once, sorted, staff keeping the first photo seen.
        public init(
            activities: [String?],
            instructors: [SessionDetailContent.Instructor],
            locations: [String?] = [],
            businesses: [BusinessOption] = []
        ) {
            var staffByName: [String: StaffOption] = [:]
            for instructor in instructors where staffByName[instructor.name] == nil {
                staffByName[instructor.name] = StaffOption(
                    name: instructor.name,
                    avatarURL: instructor.photoURL,
                    thumbHash: instructor.photoThumbHash
                )
            }
            self.init(
                locations: Set(locations.compactMap { $0 }).sorted(),
                activities: Set(activities.compactMap { $0 }).sorted(),
                staff: staffByName.values.sorted { $0.name < $1.name },
                // Each business once, by name; only worth a facet when the
                // list spans more than one.
                businesses: {
                    var seen: Set<String> = []
                    let unique = businesses.filter { seen.insert($0.name).inserted }
                    return unique.count > 1 ? unique.sorted { $0.name < $1.name } : []
                }()
            )
        }
    }
}

/// Morning, afternoon or evening — the web schedule's time-of-day facet,
/// split where availability alerts split the day (noon and 6 pm).
public enum ScheduleTimeOfDay: String, CaseIterable, Identifiable, Sendable {
    case morning, afternoon, evening

    public var id: String { rawValue }

    /// The part of the day `date` starts in, on this device's calendar.
    public init(of date: Date, calendar: Calendar = .current) {
        let hour = calendar.component(.hour, from: date)
        self = hour < 12 ? .morning : hour < 18 ? .afternoon : .evening
    }

    public var title: String {
        switch self {
        case .morning: L10n.string("schedule.time.morning", table: .schedule)
        case .afternoon: L10n.string("schedule.time.afternoon", table: .schedule)
        case .evening: L10n.string("schedule.time.evening", table: .schedule)
        }
    }

    public var systemImage: String {
        switch self {
        case .morning: "sunrise"
        case .afternoon: "sun.max"
        case .evening: "moon"
        }
    }
}

/// Every session, only the ones the viewer has booked, or only the ones
/// they haven't — the web schedule's Booking facet.
public enum ScheduleBookingFilter: String, CaseIterable, Identifiable, Sendable {
    case any, booked, notBooked

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .any: L10n.string("schedule.booking.any", table: .schedule)
        case .booked: L10n.string("schedule.booking.booked", table: .schedule)
        case .notBooked: L10n.string("schedule.booking.notBooked", table: .schedule)
        }
    }
}

/// Upcoming or past — which of the viewer's own bookings their schedule
/// lists (the web account schedule's Status facet).
public enum ScheduleWindow: String, CaseIterable, Identifiable, Sendable {
    case upcoming, past

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .upcoming: L10n.string("schedule.window.upcoming", table: .schedule)
        case .past: L10n.string("schedule.window.past", table: .schedule)
        }
    }
}

/// The schedule's one filter sheet — the web's one filter menu, as a sheet,
/// its groups in the web's order: the business's Schedule View, Location,
/// Activity, Staff, Time of day, Booking; the viewer's own Booked, Status,
/// Activity, Staff, Time of day; and, across businesses (Go), Business first. Clear resets the facets, never the layout or window.
public struct ScheduleFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    let options: ScheduleFilters.Options
    @Binding var filters: ScheduleFilters
    private let mode: Binding<ScheduleViewMode>?
    private let window: Binding<ScheduleWindow>?
    private let showsTimeOfDay: Bool
    private let showsBooking: Bool
    private let onLeaveBooked: (@MainActor () -> Void)?

    /// - Parameters:
    ///   - mode: List, Week or Month, for a screen that lays out all three.
    ///   - window: Upcoming or Past, for the viewer's own schedule.
    ///   - showsBooking: the Any / Booked / Not booked facet (the business's
    ///     Schedule, where the viewer's own places are some of the rows).
    ///   - onLeaveBooked: the viewer's own schedule's Booked switch, on; turned
    ///     off, the sheet closes and this opens the business's Schedule.
    public init(
        options: ScheduleFilters.Options,
        filters: Binding<ScheduleFilters>,
        mode: Binding<ScheduleViewMode>? = nil,
        window: Binding<ScheduleWindow>? = nil,
        showsTimeOfDay: Bool = true,
        showsBooking: Bool = false,
        onLeaveBooked: (@MainActor () -> Void)? = nil
    ) {
        self.options = options
        self._filters = filters
        self.mode = mode
        self.window = window
        self.showsTimeOfDay = showsTimeOfDay
        self.showsBooking = showsBooking
        self.onLeaveBooked = onLeaveBooked
    }

    /// The sheet's name, and its toolbar button's: "Filter".
    public static var title: String { L10n.string("schedule.filter.title", table: .schedule) }

    public var body: some View {
        NavigationStack {
            List {
                if let mode {
                    Section(L10n.string("schedule.filter.view", table: .schedule)) {
                        Picker(L10n.string("schedule.filter.view", table: .schedule), selection: mode) {
                            ForEach(ScheduleViewMode.allCases) { mode in
                                Label(mode.title, systemImage: mode.systemImage).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                if let onLeaveBooked {
                    Section {
                        Toggle(isOn: Binding(
                            get: { true },
                            set: { on in
                                guard !on else { return }
                                dismiss()
                                onLeaveBooked()
                            }
                        )) {
                            Label(L10n.string("schedule.filter.booked", table: .schedule), systemImage: "calendar.badge.checkmark")
                        }
                        .tint(brand.accentColor)
                    }
                }
                if let window {
                    Section(L10n.string("schedule.filter.status", table: .schedule)) {
                        Picker(L10n.string("schedule.filter.status", table: .schedule), selection: window) {
                            ForEach(ScheduleWindow.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                if !options.businesses.isEmpty {
                    Section(L10n.string("schedule.filter.business", table: .schedule)) {
                        ForEach(options.businesses) { business in
                            checkRow(isOn: filters.businesses.contains(business.name)) {
                                toggle(business.name, keyPath: \.businesses)
                            } label: {
                                HStack(spacing: SessionsSpacing.md) {
                                    Avatar(name: business.name, url: business.iconURL, thumbHash: business.thumbHash, size: 28, rounded: true, brandFill: true)
                                    Text(business.name)
                                }
                            }
                        }
                    }
                }
                // One place has nothing to narrow to (Android's rule too).
                if options.locations.count > 1 {
                    filterSection(
                        L10n.string("schedule.filter.location", table: .schedule),
                        options: options.locations,
                        selection: \.locations
                    )
                }
                if !options.activities.isEmpty {
                    filterSection(
                        L10n.string("schedule.filter.activity", table: .schedule),
                        options: options.activities,
                        selection: \.activities
                    )
                }
                if !options.staff.isEmpty {
                    Section(L10n.string("schedule.filter.staff", table: .schedule)) {
                        ForEach(options.staff) { staff in
                            checkRow(isOn: filters.staff.contains(staff.name)) {
                                toggle(staff.name, keyPath: \.staff)
                            } label: {
                                HStack(spacing: SessionsSpacing.md) {
                                    Avatar(name: staff.name, url: staff.avatarURL, thumbHash: staff.thumbHash, size: 28)
                                    Text(staff.name)
                                }
                            }
                        }
                    }
                }
                if showsTimeOfDay {
                    Section(L10n.string("schedule.filter.timeOfDay", table: .schedule)) {
                        ForEach(ScheduleTimeOfDay.allCases) { time in
                            checkRow(isOn: filters.times.contains(time)) {
                                if filters.times.contains(time) { filters.times.remove(time) } else { filters.times.insert(time) }
                            } label: {
                                Label(time.title, systemImage: time.systemImage)
                            }
                        }
                    }
                }
                if showsBooking {
                    Section(L10n.string("schedule.filter.booking", table: .schedule)) {
                        Picker(L10n.string("schedule.filter.booking", table: .schedule), selection: $filters.booking) {
                            ForEach(ScheduleBookingFilter.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
            }
            .navigationTitle(Self.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.string("schedule.filter.clear", table: .schedule)) {
                        filters = ScheduleFilters()
                    }
                    .disabled(!filters.isActive)
                }
                SessionsConfirmToolbarItem(.custom(L10n.string("schedule.filter.done", table: .schedule)))
            }
        }
        // Half height over the schedule, so the rows can be seen narrowing;
        // pulled up for a long staff or activity list.
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func checkRow(isOn: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            HStack {
                label().foregroundStyle(.primary)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .foregroundStyle(brand.accentTextColor)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func filterSection(
        _ title: String,
        options: [String],
        selection keyPath: WritableKeyPath<ScheduleFilters, Set<String>>
    ) -> some View {
        Section(title) {
            ForEach(options, id: \.self) { option in
                checkRow(isOn: filters[keyPath: keyPath].contains(option)) {
                    toggle(option, keyPath: keyPath)
                } label: {
                    Text(option)
                }
            }
        }
    }

    private func toggle(_ value: String, keyPath: WritableKeyPath<ScheduleFilters, Set<String>>) {
        if filters[keyPath: keyPath].contains(value) {
            filters[keyPath: keyPath].remove(value)
        } else {
            filters[keyPath: keyPath].insert(value)
        }
    }
}

/// The schedule's one filter button, for the toolbar: the funnel, filled
/// while a filter narrows the list, opening ``ScheduleFilterSheet``.
public struct ScheduleFilterButton: View {
    private let isFiltering: Bool
    private let action: () -> Void

    public init(isFiltering: Bool, action: @escaping () -> Void) {
        self.isFiltering = isFiltering
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label(
                ScheduleFilterSheet.title,
                systemImage: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
            )
        }
        // The filled funnel says it to the eye; this says it to VoiceOver.
        .accessibilityValue(isFiltering ? L10n.string("schedule.filter.active", table: .schedule) : "")
    }
}

/// The words every schedule screen shares.
public enum ScheduleCopy {
    /// "Schedule": the business's, and the viewer's own under Account.
    public static var title: String { L10n.string("schedule.title", table: .schedule) }
    /// The search box's prompt: "Search schedule".
    public static var searchPrompt: String { L10n.string("schedule.search", table: .schedule) }
    /// The search screen's title: "Search".
    public static var searchTitle: String { L10n.string("schedule.searchTitle", table: .schedule) }
}
