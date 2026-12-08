#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

/// The Schedule tab: the business's whole schedule, the shared
/// `BusinessScheduleScreen` Sessions Go pushes over a business too. This tab
/// wires it to the app: the place switcher in the bar, the session carousel,
/// the account's own sessions behind "My sessions", and the router's links
/// (a staff card's "See all", a notification's class or session).
public struct BuyerScheduleView: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BuyerRouter.self) private var router
    /// The locations and the chosen one on per-location pages, shared with Home.
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(CarouselPresenter.self) private var carousel
    @State private var path = NavigationPath()
    @State private var request: ScheduleRequest?
    /// Only the viewer's own sessions: the account holder's schedule, on the
    /// same page as the business's.
    @State private var mine = false
    @State private var mySchedule: AccountScheduleModel?
    /// Inside a stack of its own (the white label's tab), or inside the
    /// host's (a Sessions Kit element).
    private let ownsNavigationStack: Bool
    private let modeStorageKey: String
    private let initialMode: ScheduleViewMode
    private let locationSlug: String?

    /// `locationSlug` opens on one location's schedule, as the embed's
    /// `location` attribute does; `initialMode` is the layout until the
    /// viewer picks another.
    public init(
        ownsNavigationStack: Bool = true,
        // Kept from before the screen was shared, so the choice survives.
        modeStorageKey: String = "blueprintScheduleMode",
        initialMode: ScheduleViewMode = .list,
        locationSlug: String? = nil
    ) {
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
                mine: mineFilter,
                onOpenSession: { row, ordered in present(row, in: ordered) }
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
            .onChange(of: router.pendingMySchedule, initial: true) { _, pending in
                guard pending else { return }
                router.pendingMySchedule = false
                path = NavigationPath()
                request = .mine
            }
            .onChange(of: router.pendingStaffFilter, initial: true) { _, name in
                guard let name else { return }
                router.pendingStaffFilter = nil
                request = .staff(name)
            }
            .onChange(of: router.pendingActivityFilter, initial: true) { _, id in
                guard let id else { return }
                router.pendingActivityFilter = nil
                request = .activity(id)
            }
            .onChange(of: router.pendingScheduleToday, initial: true) { _, pending in
                guard pending else { return }
                router.pendingScheduleToday = false
                path = NavigationPath()
                request = .today
            }
            .onChange(of: router.pendingSession, initial: true) { _, id in
                guard let id else { return }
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

    private var mineFilter: ScheduleMine {
        ScheduleMine(
            isOn: mine,
            isSignedIn: session.isSignedIn,
            setOn: { setMine($0) },
            signIn: { session.requestSignIn(.mySessions) { setMine(true) } },
            reload: { await mySchedule?.reload() },
            content: { mode in
                AnyView(Group {
                    if let mySchedule {
                        MyScheduleContent(schedule: mySchedule, mode: mode)
                    }
                })
            }
        )
    }

    /// Turns My sessions on or off. Signed out, the screen shows its sign-in
    /// page in the list's place.
    private func setMine(_ on: Bool) {
        mine = on
        guard on, session.isSignedIn else { return }
        if mySchedule == nil || mySchedule?.handle != session.handle {
            let schedule = AccountScheduleModel(client: session.client, handle: session.handle)
            mySchedule = schedule
            Task { await schedule.reload() }
        } else {
            Task { await mySchedule?.reload() }
        }
    }
}
#endif
