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
    /// Only the viewer's own sessions (the account's Upcoming).
    case mine
    /// Only the viewer's own sessions, in the list for this visit (the
    /// account's Past, whose list a week or month calendar doesn't draw).
    /// The device's kept list/week/month choice stays as it was.
    case minePast
    /// The rows again, in place — a place booked or cancelled elsewhere shows
    /// on its row — then `focus` brought into view if it's off screen.
    case refresh(focus: ID?)
}

/// The viewer's own sessions at this business, which a host can offer as the
/// screen's "My sessions" filter. The host draws them, since each app reads
/// its own account; signed out, the screen draws the sign-in page instead.
public struct ScheduleMine {
    public var isOn: Bool
    public var isSignedIn: Bool
    public var setOn: @MainActor (Bool) -> Void
    public var signIn: @MainActor () -> Void
    public var reload: @MainActor () async -> Void
    public var content: @MainActor (ScheduleViewMode) -> AnyView

    public init(
        isOn: Bool,
        isSignedIn: Bool,
        setOn: @escaping @MainActor (Bool) -> Void,
        signIn: @escaping @MainActor () -> Void,
        reload: @escaping @MainActor () async -> Void,
        content: @escaping @MainActor (ScheduleViewMode) -> AnyView
    ) {
        self.isOn = isOn
        self.isSignedIn = isSignedIn
        self.setOn = setOn
        self.signIn = signIn
        self.reload = reload
        self.content = content
    }
}

/// A business's whole schedule — the business's Schedule in both buyer apps:
/// Blueprint's tab, and the page Sessions Go pushes over a business. A list
/// by day (or a week or a month) with the business's bookable times and
/// leagues above it, filters for activity, location and staff, and the
/// viewer's own sessions when the host offers them.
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
    private let mine: ScheduleMine?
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
    /// An activity asked for before the rows that name it had loaded.
    @State private var pendingActivity: ID?
    /// Rows at least half on screen, so a refresh's focus only scrolls when
    /// it would otherwise be out of sight.
    @State private var visibleSessionIDs: Set<ID> = []
    @State private var focus: ID?
    /// A mode for this visit only (a `minePast` request's list), over the
    /// kept one until the viewer picks another.
    @State private var modeOverride: ScheduleViewMode?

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
        mine: ScheduleMine? = nil,
        onOpenSession: @escaping @MainActor (ScheduleSession, [ScheduleSession]) -> Void
    ) {
        self.handle = handle
        self.businessName = businessName
        self.businessIconURL = businessIconURL
        self.locations = locations
        self.selectedLocation = selectedLocation
        self._request = request
        self.mine = mine
        self.onOpenSession = onOpenSession
        self._modeRaw = AppStorage(wrappedValue: initialMode.rawValue, modeStorageKey)
    }

    /// The screen's title, for the button or tab that opens it.
    public static var title: String { L10n.string("schedule.title") }

    private var mode: Binding<ScheduleViewMode> {
        Binding(
            get: { modeOverride ?? ScheduleViewMode(rawValue: modeRaw) ?? .list },
            set: {
                modeOverride = nil
                modeRaw = $0.rawValue
            }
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
        .sheet(isPresented: $showingFilters) {
            ScheduleFilterSheet(options: filterOptions, filters: $filters)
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
            mine?.setOn(false)
            var next = ScheduleFilters()
            next.staff = [name]
            filters = next
        case .activity(let id):
            mine?.setOn(false)
            pendingActivity = id
            applyPendingActivity()
        case .today:
            // The list already starts today: drop whatever would hide it.
            mine?.setOn(false)
            filters = ScheduleFilters()
        case .mine:
            mine?.setOn(true)
        case .minePast:
            modeOverride = .list
            mine?.setOn(true)
        case .refresh(let focus):
            self.focus = focus
            Task {
                if mine?.isOn == true { await mine?.reload() } else { await model?.load() }
            }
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
                    LazyVStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                        filterBar
                        if let mine, mine.isOn {
                            if mine.isSignedIn {
                                mine.content(mode.wrappedValue)
                            } else {
                                BusinessSignInPrompt(
                                    businessName: businessName,
                                    iconURL: businessIconURL,
                                    title: L10n.string("schedule.signIn.title"),
                                    message: businessName.map { String(format: L10n.string("schedule.signIn.message %@"), $0) },
                                    onSignIn: mine.signIn
                                )
                                .padding(.horizontal, -SessionsSpacing.lg)
                            }
                        } else if mode.wrappedValue != .list {
                            if filtered.isEmpty {
                                rows.isEmpty ? AnyView(scheduleEmpty) : AnyView(filteredEmpty)
                            } else {
                                ScheduleCalendar(mode: mode.wrappedValue, items: filtered, date: { $0.startAt.date }) { row in
                                    ScheduleDayList(
                                        rows: [row],
                                        locations: locations,
                                        selectedLocation: selectedLocation,
                                        onSelect: { onOpenSession($0, ordered) }
                                    )
                                }
                            }
                        } else {
                            list(model: model, rows: rows, filtered: filtered, ordered: ordered, repeating: repeating)
                        }
                    }
                    .padding(SessionsSpacing.lg)
                }
                .refreshable {
                    if mine?.isOn == true { await mine?.reload() } else { await model.load() }
                }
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
        // the stack's spacing, an empty band above the first day.
        if let booking, !booking.activities.isEmpty {
            BookingSection(model: booking)
        }
        if let leagues, !leagues.leagues.isEmpty {
            LeaguesSection(model: leagues)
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
            ForEach(ScheduleSession.days(filtered)) { day in
                VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                    ScheduleDayHeading(day.date)
                    ScheduleDayList(
                        rows: day.rows,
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
            if model.loadingMore {
                ScheduleSkeleton.dayList(rows: 2)
                    .transition(.opacity)
            }
        }
    }

    /// The page's controls in one row: how it's laid out, My sessions, and
    /// the filters (which the viewer's own sessions don't take).
    private var filterBar: some View {
        ScheduleFilterBar(mode: mode) {
            if let mine {
                ScheduleFilterChip(
                    // A performance's buyer holds tickets: "My tickets".
                    vocabulary.saysTickets ? L10n.string("schedule.filter.mineTickets") : L10n.string("schedule.filter.mine"),
                    systemImage: "person.crop.circle",
                    isOn: mine.isOn
                ) { mine.setOn(!mine.isOn) }
            }
            if mine?.isOn != true {
                ScheduleFilterChip(
                    activeFilters.isActive
                        ? String(format: L10n.string("schedule.filter.count %lld"), activeFilters.count)
                        : L10n.string("schedule.filter.title"),
                    systemImage: "line.3.horizontal.decrease",
                    isOn: activeFilters.isActive,
                    showsChevron: true
                ) { showingFilters = true }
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
            Button(L10n.string("schedule.filter.clear")) { filters = ScheduleFilters() }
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
    /// none), and passing the sheet's filters.
    private func shows(_ row: ScheduleSession) -> Bool {
        locations.scheduleShows(sessionAt: row.locationId, selected: selectedLocation)
            && activeFilters.matches(row)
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
                            room: row.room
                        )
                    }
                    .buttonStyle(.plain)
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
                SkeletonView(cornerRadius: \.full)
                    .frame(width: 180, height: 34)
                ForEach(0..<2, id: \.self) { day in
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        SkeletonText(characters: 16, font: SessionsTypography.sectionTitle)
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
