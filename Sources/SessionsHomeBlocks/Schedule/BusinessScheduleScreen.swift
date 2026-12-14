import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

/// Something a host asks the Schedule screen to do: a link or a tap elsewhere
/// that lands on it filtered, at today, or refreshed. The screen applies it
/// and clears it.
public enum ScheduleRequest: Equatable, Sendable {
    /// Only this instructor's sessions (a staff card's "See all").
    case staff(String)
    /// Only this class's sessions, once the rows have loaded (a notification's
    /// `?activity=`, a session page's "More <class>").
    case activity(ID)
    /// Today, with nothing filtered out (a home "scheduleToday" CTA).
    case today
    /// The whole schedule searched for this (the viewer's own schedule's
    /// Booked switch turned off, carrying its search over).
    case search(String)
    /// The rows again, in place — a place booked or cancelled elsewhere shows
    /// on its row — then `focus` brought into view if it's off screen.
    case refresh(focus: ID?)
}

/// A business's whole schedule — the business's Schedule in both buyer apps:
/// Blueprint's tab, and the page Sessions Go pushes over a business. A list
/// by day (or a week or a month) with the business's bookable times and
/// leagues above it, the search box in the bar, and one filter button whose
/// sheet holds the layout and every facet. The viewer's own places stand
/// out on their rows; their own schedule is the account's (Account ›
/// Schedule), never a mode of this one.
///
/// It relies on the host's `NavigationStack`, `brandTheme`, vocabulary and
/// `VerticalsHost`; the host opens a session (`onOpenSession`) its own way.
public struct BusinessScheduleScreen: View {
    private let handle: String
    private let businessName: String?
    private let businessIconURL: URL?
    private let locations: PublicLocationPages
    private let selectedLocation: ID?
    @Binding private var request: ScheduleRequest?
    private let onOpenSession: @MainActor (ScheduleSession, [ScheduleSession]) -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    @AppStorage private var modeRaw: String
    @State private var model: BusinessScheduleModel?
    @State private var leagues: LeaguesSectionModel?
    @State private var booking: BookingSectionModel?
    @State private var filters = ScheduleFilters()
    @State private var showingFilters = false
    @State private var search = ""
    /// An activity asked for before the rows that name it had loaded.
    @State private var pendingActivity: ID?
    /// Rows at least half on screen, so a refresh's focus only scrolls when
    /// it would otherwise be out of sight.
    @State private var visibleSessionIDs: Set<ID> = []
    @State private var focus: ID?

    /// `modeStorageKey` keeps list, week or month on this device;
    /// `initialMode` is the layout until the viewer picks one.
    public init(
        handle: String,
        businessName: String? = nil,
        businessIconURL: URL? = nil,
        locations: PublicLocationPages = .none,
        selectedLocation: ID? = nil,
        request: Binding<ScheduleRequest?> = .constant(nil),
        modeStorageKey: String = "scheduleViewMode",
        initialMode: ScheduleViewMode = .list,
        onOpenSession: @escaping @MainActor (ScheduleSession, [ScheduleSession]) -> Void
    ) {
        self.handle = handle
        self.businessName = businessName
        self.businessIconURL = businessIconURL
        self.locations = locations
        self.selectedLocation = selectedLocation
        self._request = request
        self.onOpenSession = onOpenSession
        self._modeRaw = AppStorage(wrappedValue: initialMode.rawValue, modeStorageKey)
    }

    /// The screen's title, for the button or tab that opens it.
    public static var title: String { ScheduleCopy.title }

    private var mode: Binding<ScheduleViewMode> {
        Binding(
            get: { ScheduleViewMode(rawValue: modeRaw) ?? .list },
            set: { modeRaw = $0.rawValue }
        )
    }

    public var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ScheduleSkeleton()
            }
        }
        .navigationTitle(Self.title)
        .background(brand.surfaceSecondaryBackground)
        .searchable(
            text: $search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: ScheduleCopy.searchPrompt
        )
        .toolbar {
            // Search and every filter in one place: the box above, this
            // button's sheet for the layout and the facets.
            ToolbarItem(placement: .primaryAction) {
                ScheduleFilterButton(isFiltering: activeFilters.isActive) { showingFilters = true }
            }
        }
        .sheet(isPresented: $showingFilters) {
            ScheduleFilterSheet(
                options: filterOptions,
                filters: $filters,
                mode: mode,
                showsBooking: offersBookingFacet
            )
            .brandTheme(brand)
            .tint(brand.accentTextColor)
        }
        // Made on appear, not in the task, so a kept schedule draws on the
        // first frame rather than after a skeleton.
        .onAppear { makeModels() }
        .task(id: handle) {
            let (model, leagues, booking) = makeModels()
            async let schedule: Void = model.load()
            async let leagueList: Void = leagues.load()
            async let bookingList: Void = booking.load()
            _ = await (schedule, leagueList, bookingList)
            applyPendingActivity()
        }
        .onChange(of: request, initial: true) { _, _ in apply() }
    }

    @discardableResult
    private func makeModels() -> (BusinessScheduleModel, LeaguesSectionModel, BookingSectionModel) {
        if let model, let leagues, let booking, model.handle == handle {
            return (model, leagues, booking)
        }
        let model = BusinessScheduleModel(client: host.client, handle: handle)
        let leagues = LeaguesSectionModel(host: host, handle: handle)
        let booking = BookingSectionModel(host: host, handle: handle)
        self.model = model
        self.leagues = leagues
        self.booking = booking
        return (model, leagues, booking)
    }

    // MARK: - Requests

    private func apply() {
        guard let request else { return }
        self.request = nil
        switch request {
        case .staff(let name):
            search = ""
            var next = ScheduleFilters()
            next.staff = [name]
            filters = next
        case .activity(let id):
            search = ""
            pendingActivity = id
            applyPendingActivity()
        case .today:
            // The list already starts today: drop whatever would hide it.
            search = ""
            filters = ScheduleFilters()
        case .search(let text):
            filters = ScheduleFilters()
            search = text
        case .refresh(let focus):
            self.focus = focus
            Task { await model?.load() }
        }
    }

    /// Filters to an asked-for activity once its rows are here. One whose
    /// sessions aren't on the first page shows the whole schedule.
    private func applyPendingActivity() {
        guard let id = pendingActivity, let model else { return }
        switch model.status {
        case .loaded, .failed: break
        case .idle, .loading: return
        }
        var next = ScheduleFilters()
        if let name = model.rows.first(where: { $0.activityId == id })?.activityName {
            next.activities = [name]
        }
        filters = next
        pendingActivity = nil
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ model: BusinessScheduleModel) -> some View {
        LoadingView(model.status, retry: { Task { await model.load() } }) { rows in
            let filtered = rows.filter(shows)
            let repeating = ScheduleSession.repeatingActivities(rows)
            // In time order across days, so a carousel swipes chronologically.
            let ordered = filtered.sorted { $0.startAt.date < $1.startAt.date }
            ScrollViewReader { proxy in
                ScrollView {
                    // Pinned: a week's header (the list) or the calendar's
                    // day strip (Week, Month) stays under the bar while the
                    // sessions beneath it scroll.
                    LazyVStack(alignment: .leading, spacing: SessionsSpacing.xl, pinnedViews: [.sectionHeaders]) {
                        // The top gap as a row, not padding: a pinned header
                        // sticks inside the stack's padding, which would
                        // leave a band of rows showing above it.
                        Color.clear.frame(height: 0)
                        if mode.wrappedValue != .list {
                            if filtered.isEmpty {
                                rows.isEmpty ? AnyView(scheduleEmpty) : AnyView(filteredEmpty)
                            } else {
                                ScheduleCalendar(
                                    mode: mode.wrappedValue,
                                    items: filtered,
                                    date: { $0.startAt.date },
                                    emptyDay: vocabulary.scheduleNoneUpcoming
                                ) { day in
                                    ScheduleDayList(
                                        rows: day,
                                        marksBooked: true,
                                        locations: locations,
                                        selectedLocation: selectedLocation,
                                        onSelect: { onOpenSession($0, ordered) }
                                    )
                                }
                                .padding(.horizontal, SessionsSpacing.lg)
                            }
                        } else {
                            list(model: model, rows: rows, filtered: filtered, ordered: ordered, repeating: repeating)
                        }
                    }
                    .padding(.bottom, SessionsSpacing.lg)
                }
                .refreshable { await model.load() }
                // A place swap folds rows in and out rather than popping them.
                .sessionsAnimation(value: selectedLocation)
                .onChange(of: focus) { _, target in
                    guard let target else { return }
                    focus = nil
                    guard filtered.contains(where: { $0.id == target }), !visibleSessionIDs.contains(target) else { return }
                    withAnimation(.easeInOut) { proxy.scrollTo(target, anchor: .center) }
                }
            }
        } empty: {
            EmptyView()
        } skeleton: {
            ScheduleSkeleton()
        }
    }

    @ViewBuilder
    private func list(
        model: BusinessScheduleModel,
        rows: [ScheduleSession],
        filtered: [ScheduleSession],
        ordered: [ScheduleSession],
        repeating: Set<ID>
    ) -> some View {
        // Only when they have something to show: an empty section still takes
        // the stack's spacing, an empty band above the first day. A search
        // is for sessions, so it sets them aside.
        let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty
        if !searching, let booking, !booking.activities.isEmpty {
            BookingSection(model: booking)
                .padding(.horizontal, SessionsSpacing.lg)
        }
        if !searching, let leagues, !leagues.leagues.isEmpty {
            LeaguesSection(model: leagues)
                .padding(.horizontal, SessionsSpacing.lg)
        }
        if rows.isEmpty {
            // A league business's schedule is its leagues, and a booking
            // business's is its bookable times.
            if (leagues?.leagues.isEmpty ?? true) && (booking?.activities.isEmpty ?? true) {
                scheduleEmpty
            }
        } else if filtered.isEmpty {
            filteredEmpty
        } else {
            // By week, each under a header that stays pinned while its days
            // scroll ("This week", "Next week", "Dec 21 – 27"), then by day.
            ForEach(ScheduleWeek.group(ordered, date: { $0.startAt.date })) { week in
                Section {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                        ForEach(week.days) { day in
                            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                                ScheduleWeekDayHeading(day.date)
                                ScheduleDayList(
                                    rows: day.items,
                                    marksBooked: true,
                                    locations: locations,
                                    selectedLocation: selectedLocation,
                                    onSelect: { onOpenSession($0, ordered) },
                                    onReachRow: { await model.loadMoreIfNeeded(currentItem: $0) },
                                    onVisibilityChange: { id, visible in
                                        if visible { visibleSessionIDs.insert(id) } else { visibleSessionIDs.remove(id) }
                                    }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, SessionsSpacing.lg)
                    // The stack's spacing already sits between a header and
                    // its days; pull the first day up under its week.
                    .padding(.top, SessionsSpacing.sm - SessionsSpacing.xl)
                } header: {
                    ScheduleWeekHeader(start: week.start, count: week.count)
                }
            }
            if model.loadingMore {
                ScheduleSkeleton.dayList(rows: 2)
                    .padding(.horizontal, SessionsSpacing.lg)
                    .transition(.opacity)
            }
        }
    }

    private var scheduleEmpty: some View {
        SessionsEmptyState(vocabulary.scheduleNoneUpcoming, message: vocabulary.scheduleEmptyHint, systemImage: "calendar")
            .frame(maxWidth: .infinity)
            .padding(.top, SessionsSpacing.xxl)
    }

    private var filteredEmpty: some View {
        SessionsEmptyState(vocabulary.scheduleNoMatching, systemImage: "line.3.horizontal.decrease.circle") {
            Button(L10n.string("schedule.filter.clear")) {
                filters = ScheduleFilters()
                search = ""
            }
                .buttonStyle(.sessions(.secondary, fullWidth: false))
                .padding(.top, SessionsSpacing.sm)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, SessionsSpacing.xxl)
    }

    // MARK: - Filtering

    /// The sheet's filters as they apply: on per-location pages the switcher
    /// owns location, so a name picked before the pages were turned on is
    /// set aside rather than filtering out of sight.
    private var activeFilters: ScheduleFilters {
        guard locations.isEnabled else { return filters }
        var next = filters
        next.locations = []
        return next
    }

    /// Whether `row` is on the schedule: at the switcher's location (or with
    /// none), passing the sheet's filters and naming what's searched for.
    private func shows(_ row: ScheduleSession) -> Bool {
        locations.scheduleShows(sessionAt: row.locationId, selected: selectedLocation)
            && activeFilters.matches(row)
            && ScheduleFilters.searchMatches(search, row)
    }

    /// Booked / Not booked, once the viewer holds a place on any loaded row:
    /// signed out, or with nothing booked, it would only empty the list.
    private var offersBookingFacet: Bool {
        filters.booking != .any || (model?.rows.contains { $0.booking != nil } ?? false)
    }

    private var filterOptions: ScheduleFilters.Options {
        // One control per facet: the switcher owns location on per-location
        // pages, so the sheet leaves it out.
        ScheduleFilters.Options(rows: model?.rows ?? [], includeLocations: !locations.isEnabled)
    }
}

// MARK: - Day list

/// A day's sessions in one card, divided rows — the schedule's own layout,
/// which the home page's schedule slot previews too.
struct ScheduleDayList: View {
    let rows: [ScheduleSession]
    /// The viewer's booked rows stand out (the Schedule's own list; the
    /// home page's preview keeps them quiet).
    var marksBooked = false
    var locations: PublicLocationPages = .none
    var selectedLocation: ID? = nil
    let onSelect: @MainActor (ScheduleSession) -> Void
    /// Fired as each row appears, so the schedule can page near the end.
    var onReachRow: @MainActor (ScheduleSession) async -> Void = { _ in }
    /// Reports when a row crosses the 50%-visible threshold.
    var onVisibilityChange: @MainActor (ID, Bool) -> Void = { _, _ in }

    var body: some View {
        SessionsCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    Button {
                        onSelect(row)
                    } label: {
                        ScheduleSessionRow(
                            title: row.title,
                            start: row.startAt.date,
                            end: row.endAt?.date,
                            instructors: row.instructors,
                            place: locations.rowPlace(sessionAt: row.locationId, selected: selectedLocation),
                            cover: row.cover,
                            booking: row.booking,
                            checkedIn: row.checkedIn,
                            room: row.room,
                            marksBooked: marksBooked,
                            isPast: (row.endAt?.date ?? row.startAt.date) < .now
                        )
                    }
                    .buttonStyle(.plain)
                    // Where the session's page zooms out of, when the list zooms.
                    .sessionZoomSource(row.id.rawValue)
                    // A stable id, so a refresh can bring this row back into view.
                    .id(row.id)
                    .task { await onReachRow(row) }
                    .onScrollVisibilityChange(threshold: 0.5) { onVisibilityChange(row.id, $0) }
                    if index < rows.count - 1 {
                        ScheduleRowDivider()
                    }
                }
            }
        }
    }
}

// MARK: - Skeleton

/// The schedule while it loads: day headings over the real day list, fed
/// placeholder rows and drawn as its own skeleton, so the time column, avatars
/// and dividers sit exactly where the loaded rows will.
public struct ScheduleSkeleton: View {
    public init() {}

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // The list's first week header, then its days.
                SkeletonText(characters: 10, font: SessionsTypography.sectionTitle)
                    .padding(.vertical, SessionsSpacing.sm)
                ForEach(0..<2, id: \.self) { day in
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        SkeletonText(characters: 18, font: SessionsTypography.rowTitleStrong)
                        Self.dayList(rows: day == 0 ? 3 : 2)
                    }
                }
            }
            .padding(SessionsSpacing.lg)
        }
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }

    /// `count` placeholder rows in the day list's own card.
    public static func dayList(rows count: Int) -> some View {
        ScheduleDayList(rows: placeholderRows(count), onSelect: { _ in })
            .skeleton()
    }

    static func placeholderRows(_ count: Int) -> [ScheduleSession] {
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
        return (0..<count).map { index in
            ScheduleSession(
                id: ID("skeleton-\(index)"),
                title: "Morning flow class",
                startAt: DateTime(start),
                endAt: DateTime(start.addingTimeInterval(3600)),
                locationName: "Main studio",
                instructors: [.init(id: ID("skeleton-staff"), name: "Instructor name", photoURL: nil, photoThumbHash: nil)]
            )
        }
    }
}
