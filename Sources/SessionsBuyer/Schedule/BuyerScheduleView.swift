#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

/// The Schedule tab: the business's whole schedule, the shared
/// `BusinessScheduleScreen` Sessions Go pushes over a business too. This tab
/// wires it to the app: the place switcher in the bar, the session carousel,
/// and the router's links (a staff card's "See all", a notification's class
/// or session, a search carried over from Account › Schedule).
///
/// `presentation` splits it across the white label's tabs: the Schedule tab
/// browses (`.browse`, nothing over its bar but the layout), and the search
/// tab apart at the tab bar's end searches and filters it (`.search`), taking
/// the router's searched and filtered links. Sessions Kit's element keeps
/// both in one (`.searchInBar`).
public struct BuyerScheduleView: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BuyerRouter.self) private var router
    /// The locations and the chosen one on per-location pages, shared with Home.
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(CarouselPresenter.self) private var carousel
    @State private var path = NavigationPath()
    @State private var request: ScheduleRequest?
    /// Inside a stack of its own (the white label's tab), or inside the
    /// host's (a Sessions Kit element).
    private let ownsNavigationStack: Bool
    private let modeStorageKey: String
    private let initialMode: ScheduleViewMode
    private let locationSlug: String?
    private let presentation: SchedulePresentation

    /// `locationSlug` opens on one location's schedule, as the embed's
    /// `location` attribute does; `initialMode` is the layout until the
    /// viewer picks another.
    public init(
        ownsNavigationStack: Bool = true,
        // Kept from before the screen was shared, so the choice survives.
        modeStorageKey: String = "blueprintScheduleMode",
        initialMode: ScheduleViewMode = .list,
        locationSlug: String? = nil,
        presentation: SchedulePresentation = .searchInBar
    ) {
        self.presentation = presentation
        self.ownsNavigationStack = ownsNavigationStack
        self.modeStorageKey = modeStorageKey
        self.initialMode = initialMode
        self.locationSlug = locationSlug
    }

    public var body: some View {
        if ownsNavigationStack {
            NavigationStack(path: $path) { screen }
        } else {
            screen
        }
    }

    private var selectedLocation: ID? {
        if let locationSlug, let location = chrome.locations.location(slug: locationSlug) {
            return location.id
        }
        return chrome.selectedLocationId
    }

    private var screen: some View {
            BusinessScheduleScreen(
                handle: session.handle,
                businessName: chrome.chrome?.name,
                businessIconURL: chrome.chrome?.iconURL,
                locations: chrome.locations,
                selectedLocation: selectedLocation,
                request: $request,
                modeStorageKey: modeStorageKey,
                initialMode: initialMode,
                presentation: presentation,
                // The search tab's field searches into the router's query,
                // so a carried-over search lands in it.
                searchText: presentation == .search && router.offers(.search) ? scheduleQuery : nil,
                onOpenSession: { row, ordered in present(row, in: ordered) }
            )
            // The business's pill, opening its nav (where the host has one).
            .businessNavTitle(
                .schedule,
                pageTitle: presentation == .search ? ScheduleCopy.searchTitle : nil,
                hasBackButton: !ownsNavigationStack,
                barActions: 1,
                // The bar's search box, or the search screen's field: an
                // inline bar, the page named in the pill.
                namesPageInPill: presentation != .browse
            )
            .toolbar {
                // Per-location pages: the place Home and Schedule are for. It
                // stands in for the filter sheet's location facet.
                if locationSlug == nil, let switcher = chrome.placeSwitcher {
                    ToolbarItem(placement: .subtitle) {
                        PublicPlaceSwitcher(switcher) { chrome.selectedLocationId = $0 }
                    }
                }
            }
            .navigationDestination(for: BuyerRoute.self) { route in
                if case .session(let id, let handle, let title, let preview) = route {
                    SessionDetailView(sessionId: id, handle: handle, title: title, preview: preview.value)
                }
            }
            .verticalsDestinations()
            .onChange(of: router.pendingScheduleSearch, initial: true) { _, text in
                guard let text, takesSearches else { return }
                router.pendingScheduleSearch = nil
                path = NavigationPath()
                request = .search(text)
            }
            .onChange(of: router.pendingStaffFilter, initial: true) { _, name in
                guard let name, takesSearches else { return }
                router.pendingStaffFilter = nil
                // From a session pushed over the schedule: back to the list,
                // filtered, rather than the filter landing out of sight.
                path = NavigationPath()
                request = .staff(name)
            }
            .onChange(of: router.pendingActivityFilter, initial: true) { _, id in
                guard let id, takesSearches else { return }
                router.pendingActivityFilter = nil
                path = NavigationPath()
                request = .activity(id)
            }
            .onChange(of: router.pendingScheduleToday, initial: true) { _, pending in
                guard pending, presentation.takesScheduleLinks else { return }
                router.pendingScheduleToday = false
                path = NavigationPath()
                request = .today
            }
            .onChange(of: router.pendingSession, initial: true) { _, id in
                guard let id, presentation.takesScheduleLinks else { return }
                router.pendingSession = nil
                path = NavigationPath([BuyerRoute.session(id: id, handle: session.handle, title: "")])
            }
            // Back from the carousel: a place booked or cancelled there shows
            // on its row, and the list comes back to the last one viewed.
            .onChange(of: carousel.current?.id) { old, new in
                guard new == nil, old != nil else { return }
                request = .refresh(focus: carousel.lastViewedSelection)
            }
    }

    private var scheduleQuery: Binding<String> {
        Binding(get: { router.scheduleQuery }, set: { router.scheduleQuery = $0 })
    }

    /// Whether the router's searched and filtered links land here: the
    /// search tab's, or a schedule that searches in its own bar.
    private var takesSearches: Bool { presentation.takesSearchLinks }

    /// The session carousel over the schedule, swiping through `ordered`.
    private func present(_ row: ScheduleSession, in ordered: [ScheduleSession]) {
        let repeating = ScheduleSession.repeatingActivities(ordered)
        let refs = ordered.map {
            SessionRef(
                id: $0.id,
                handle: session.handle,
                title: $0.title,
                startAt: $0.startAt.date,
                endAt: $0.endAt?.date,
                preview: $0.preview(hasOtherDates: $0.activityId.map(repeating.contains) ?? false)
            )
        }
        carousel.present(items: refs, selection: row.id)
    }
}
#endif
