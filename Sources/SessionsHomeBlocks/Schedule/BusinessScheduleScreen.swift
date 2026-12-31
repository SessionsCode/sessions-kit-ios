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

/// Where a ``BusinessScheduleScreen`` keeps its search and filters.
public enum SchedulePresentation: Equatable, Sendable {
    /// The search field in the bar and one filter button whose sheet holds
    /// the layout and every facet: a host with no search of its own
    /// (Sessions Kit's element).
    case searchInBar
    /// The whole schedule with nothing over it but a layout menu: the host
    /// searches elsewhere (the app's search tab, a search button), so the bar
    /// keeps clear of the page menu its title opens.
    case browse
    /// The search screen: the search field (inside a search tab's stack, iOS
    /// draws it in the tab bar), the header with the one filter button whose
    /// sheet holds every facet, and the sessions that match as a list. The
    /// query is the host's `searchText` where it passes one.
    case search
    /// The whole schedule, its search a button at the foot of the screen's
    /// trailing corner (a page pushed inside another app's tabs, with no
    /// search tab of its own: Sessions Go). Tapped, it opens into the field
    /// and every facet comes in as a row of menus under the bar.
    case searchButton

    /// Showing as the search screen: the search tab's, or the search button
    /// opened (`searchPresented`). Closed, the schedule shows everything again.
    public func isSearchScreen(searchPresented: Bool) -> Bool {
        switch self {
        case .search: true
        case .searchButton: searchPresented
        case .searchInBar, .browse: false
        }
    }

    /// Whether the search and filters narrow the list: in the bar's search,
    /// or on the search screen. A schedule that searches elsewhere lists
    /// everything at its place.
    public func narrows(searchPresented: Bool) -> Bool {
        self == .searchInBar || isSearchScreen(searchPresented: searchPresented)
    }

    /// Whether a host's searched and filtered links (a staff card's "See
    /// all", a class's link, a carried-over search) land here: everywhere
    /// but the schedule that only browses.
    public var takesSearchLinks: Bool { self != .browse }

    /// Whether today's link and a session's land here: everywhere but the
    /// search tab, which only searches.
    public var takesScheduleLinks: Bool { self != .search }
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
    private let presentation: SchedulePresentation
    @Binding private var request: ScheduleRequest?
    private let onOpenSession: @MainActor (ScheduleSession, [ScheduleSession]) -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    /// The calendar the week list groups its days by.
    @Environment(\.calendar) private var calendar
    @AppStorage private var modeRaw: String
    @State private var model: BusinessScheduleModel?
    @State private var leagues: LeaguesSectionModel?
    @State private var booking: BookingSectionModel?
    @State private var filters = ScheduleFilters()
    @State private var showingFilters = false
    @State private var ownSearch = ""
    /// The host's query, when its field is the host's (a search tab's).
    private let searchText: Binding<String>?
    /// The search button opened into its field (`.searchButton`).
    @State private var searchPresented = false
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
        presentation: SchedulePresentation = .searchInBar,
        searchText: Binding<String>? = nil,
        onOpenSession: @escaping @MainActor (ScheduleSession, [ScheduleSession]) -> Void
    ) {
        self.handle = handle
        self.businessName = businessName
        self.businessIconURL = businessIconURL
        self.locations = locations
        self.selectedLocation = selectedLocation
        self.presentation = presentation
        self.searchText = searchText
        self._request = request
        self.onOpenSession = onOpenSession
        self._modeRaw = AppStorage(wrappedValue: initialMode.rawValue, modeStorageKey)
    }

    /// The screen's title, for the button or tab that opens it.
    public static var title: String { ScheduleCopy.title }

    /// What the floating search button (`.searchButton`) takes at the foot
    /// of the screen: the system's glass button and the gap above it.
    static let searchButtonRoom: CGFloat = 48

    /// What's searched for: the host's query, else the screen's own.
    private var searchBinding: Binding<String> { searchText ?? $ownSearch }

    private var search: String {
        get { searchBinding.wrappedValue }
        nonmutating set { searchBinding.wrappedValue = newValue }
    }

    private var mode: Binding<ScheduleViewMode> {
        Binding(
            // Search results are a list: the layout is the schedule's.
            get: { isSearchScreen ? .list : ScheduleViewMode(rawValue: modeRaw) ?? .list },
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
        .navigationTitle(presentation == .search ? ScheduleCopy.searchTitle : Self.title)
        .background(brand.surfaceSecondaryBackground)
        .modifier(SearchPlacement(presentation: presentation, search: searchBinding, isPresented: $searchPresented))
        .toolbar {
            if presentation == .searchInBar || isSearchScreen {
                // Search and every filter in one place: the field, and this
                // one button's sheet holding every facet. On the search
                // screen it stays in the header while the field is focused,
                // and counts the filters that narrow the results.
                ToolbarItem(placement: .primaryAction) {
                    ScheduleFilterButton(isFiltering: activeFilters.isActive) { showingFilters = true }
                        .badge(isSearchScreen ? activeFilters.count : 0)
                }
            } else if presentation == .browse || presentation == .searchButton {
                // The one thing the filter sheet held that isn't a filter;
                // the search screen holds the rest.
                ToolbarItem(placement: .primaryAction) {
                    ScheduleLayoutMenu(mode: mode)
                }
            }
            if presentation == .searchButton {
                // The search button at the foot of the screen, in its
                // trailing corner; tapped, it opens into the field.
                ToolbarSpacer(.flexible, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
        }
        .sheet(isPresented: $showingFilters) {
            ScheduleFilterSheet(
                options: filterOptions,
                filters: $filters,
                // Search results are a list: the sheet is only filters there.
                mode: isSearchScreen ? nil : mode,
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
        // The search button's Cancel: the system clears the query; the
        // filters go with it, so the schedule is whole again.
        .onChange(of: searchPresented) { _, presented in
            if presentation == .searchButton, !presented { filters = ScheduleFilters() }
        }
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
        perform(request)
    }

    /// A row's long press: the schedule filtered to its class's dates.
    private func showDates(of row: ScheduleSession) {
        guard let id = row.activityId else { return }
        perform(.activity(id))
    }

    private func perform(_ request: ScheduleRequest) {
        // A searched or filtered schedule opens the search button into its
        // screen, where the filter shows on its chip.
        if presentation == .searchButton {
            switch request {
            case .staff, .activity, .search: searchPresented = true
            case .today, .refresh: break
            }
        }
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
                Group {
                if mode.wrappedValue == .week, !filtered.isEmpty {
                    // The week as one list: its header and strip pinned as
                    // the list's index, a heading per day pinned under them.
                    // It scrolls itself.
                    ScheduleCalendar(
                        mode: .week,
                        items: filtered,
                        date: { $0.startAt.date },
                        emptyDay: vocabulary.scheduleNoneUpcoming,
                        agenda: true,
                        isDayFilteredOut: { day in hidesSessions(on: day, rows: rows) },
                        // The search button floats over the list's foot, in
                        // its trailing corner: the next week's capsule ends
                        // above it.
                        bottomRoom: presentation == .searchButton ? Self.searchButtonRoom : 0
                    ) { day in
                        ScheduleDayList(
                            rows: day,
                            marksBooked: true,
                            locations: locations,
                            selectedLocation: selectedLocation,
                            onSelect: { onOpenSession($0, ordered) },
                            onVisibilityChange: { id, visible in
                                if visible { visibleSessionIDs.insert(id) } else { visibleSessionIDs.remove(id) }
                            },
                            repeating: repeating,
                            onMoreOf: showDates(of:),
                            onMoreFrom: { perform(.staff($0)) }
                        )
                    }
                } else {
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
                                        onSelect: { onOpenSession($0, ordered) },
                                        repeating: repeating,
                                        onMoreOf: showDates(of:),
                                        onMoreFrom: { perform(.staff($0)) }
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
                }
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
        let searching = !search.trimmingCharacters(in: .whitespaces).isEmpty || (isSearchScreen && activeFilters.isActive)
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
                                    },
                                    repeating: repeating,
                                    onMoreOf: showDates(of:),
                                    onMoreFrom: { perform(.staff($0)) }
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

    private var isSearchScreen: Bool { presentation.isSearchScreen(searchPresented: searchPresented) }

    private var narrows: Bool { presentation.narrows(searchPresented: searchPresented) }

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
            && (!narrows || (activeFilters.matches(row) && ScheduleFilters.searchMatches(search, row)))
    }

    /// Whether the search or filters hide sessions on `day` at the switcher's
    /// place: the week list's day then says "No results", not that nothing
    /// is on.
    private func hidesSessions(on day: Date, rows: [ScheduleSession]) -> Bool {
        guard narrows else { return false }
        return rows.contains { row in
            calendar.isDate(row.startAt.date, inSameDayAs: day)
                && locations.scheduleShows(sessionAt: row.locationId, selected: selectedLocation)
                && !shows(row)
        }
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

// MARK: - Presentation

/// The search field where the presentation keeps it: in the bar, the host's
/// (a search tab draws it at the foot of the screen), or nowhere.
private struct SearchPlacement: ViewModifier {
    let presentation: SchedulePresentation
    @Binding var search: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        switch presentation {
        case .searchInBar:
            content.searchable(
                text: $search,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: ScheduleCopy.searchPrompt
            )
        case .search:
            // Inside a search tab's stack, iOS draws the field in the tab bar
            // at the foot of the screen. The header (title, the one filter
            // button) stays while the field is focused or holds a query.
            content
                .searchable(text: $search, prompt: ScheduleCopy.searchPrompt)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        case .searchButton:
            // iOS 26 draws the field at the foot of the screen; minimized,
            // it's a search button in the trailing corner until tapped.
            content
                .searchable(text: $search, isPresented: $isPresented, prompt: ScheduleCopy.searchPrompt)
                .searchToolbarBehavior(.minimize)
                // The header (title, filter button) stays while searching,
                // so the one filter control is always in reach.
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                // The host's tab bar would take the foot of the screen (and
                // push the search up into the nav bar): a pushed schedule
                // gives it up, as a detail page does.
                .toolbarVisibility(.hidden, for: .tabBar)
        case .browse:
            content
        }
    }
}

// MARK: - Day list

/// A day's sessions in one card, divided rows — the schedule's own layout,
/// which the home page's schedule slot previews too.
struct ScheduleDayList: View {
    @Environment(\.brandTheme) private var brand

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
    /// A press and hold peeks at the row's session (off for the skeleton).
    var peeks = true
    /// The classes with more than one date here, whose long press offers
    /// "More dates for …".
    var repeating: Set<ID> = []
    /// The schedule filtered to a class's dates, or to an instructor's
    /// sessions, from a row's long press; nil leaves them out.
    var onMoreOf: (@MainActor (ScheduleSession) -> Void)? = nil
    var onMoreFrom: (@MainActor (String) -> Void)? = nil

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
                            booking: row.booking,
                            checkedIn: row.checkedIn,
                            room: row.room,
                            holding: row.holding,
                            marksBooked: marksBooked,
                            isPast: (row.endAt?.date ?? row.startAt.date) < .now
                        )
                    }
                    .buttonStyle(.plain)
                    .scheduleSessionPeek(row, isEnabled: peeks, actions: peekActions(row))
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
            // A booked row's wash and bar keep to the card's rounded
            // corners, as the web's clipped day list and Android's card do.
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
    }
    /// A row's long press: its page, then the class's other dates (when it
    /// has more than one here) and its instructors' sessions.
    private func peekActions(_ row: ScheduleSession) -> ScheduleSessionPeekActions {
        var actions = ScheduleSessionPeekActions(open: { onSelect(row) }, moreFrom: onMoreFrom)
        if let onMoreOf, let activity = row.activityId, repeating.contains(activity) {
            actions.moreOf = { onMoreOf(row) }
        }
        return actions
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
        ScheduleDayList(rows: placeholderRows(count), onSelect: { _ in }, peeks: false)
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
