#if canImport(UIKit)
import SwiftUI
import SessionsDesignSystem
import SessionsModels
import SessionsVerticals

/// Account › Schedule: the viewer's own bookings at this business, the web's
/// `/account/schedule`. Pushed from the account (its Schedule row, the card's
/// bookings, an `/account/schedule` link), so the back button says Account
/// and it never reads as the business's Schedule. The search box and one
/// filter sheet (Upcoming or Past, activity, staff, time of day, and Booked —
/// on, and turned off it opens the business's Schedule), and Add to calendar
/// for a feed of these bookings alone.
struct AccountScheduleScreen: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BuyerRouter.self) private var router
    @Environment(VerticalsHost.self) private var verticals
    @Environment(\.brandTheme) private var brand
    @State private var schedule: AccountScheduleModel?
    @State private var feed: ScheduleCalendarFeed?
    @State private var filters = ScheduleFilters()
    @State private var search = ""
    @State private var window: ScheduleWindow = .upcoming
    @State private var showingFilters = false
    /// The business's Schedule pushed here, for a host with no Schedule tab
    /// to switch to (Sessions Kit).
    @State private var showingSchedule = false

    var body: some View {
        Group {
            if !session.isSignedIn {
                ScrollView {
                    AccountElementSignIn(title: L10n.string("elements.signIn.reservations"))
                        .padding()
                }
            } else if let schedule {
                ScrollView {
                    MyScheduleContent(
                        schedule: schedule,
                        mode: .list,
                        matches: matches,
                        onClearFilters: {
                            filters = ScheduleFilters()
                            search = ""
                        },
                        onBrowse: browse
                    )
                    .padding()
                }
                .refreshable { await schedule.reload() }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        ForEach(0..<3, id: \.self) { _ in BookingRowCardSkeleton() }
                    }
                    .padding()
                }
                .scrollDisabled(true)
            }
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(ScheduleCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: ScheduleCopy.searchPrompt
        )
        .toolbar {
            if let feed {
                ToolbarItem(placement: .primaryAction) { ScheduleCalendarMenu(feed: feed) }
            }
            ToolbarItem(placement: .primaryAction) {
                ScheduleFilterButton(isFiltering: filters.isActive || window != .upcoming) { showingFilters = true }
            }
        }
        .sheet(isPresented: $showingFilters) {
            ScheduleFilterSheet(
                options: ScheduleFilters.Options(
                    activities: schedule?.rows.map(\.activityName) ?? [],
                    instructors: schedule?.rows.flatMap(\.instructors) ?? []
                ),
                filters: $filters,
                window: $window,
                onLeaveBooked: leaveBooked
            )
            .brandTheme(brand)
            .tint(brand.accentTextColor)
        }
        .navigationDestination(isPresented: $showingSchedule) {
            BuyerScheduleView(ownsNavigationStack: false)
        }
        .onChange(of: window) { _, window in
            schedule?.window = window == .past ? .past : .upcoming
        }
        .task(id: "\(session.handle)-\(session.currentUser?.id.rawValue ?? "")") {
            guard session.isSignedIn else {
                schedule = nil
                feed = nil
                return
            }
            if schedule?.handle != session.handle {
                schedule = AccountScheduleModel(
                    client: session.client,
                    handle: session.handle,
                    window: window == .past ? .past : .upcoming
                )
            }
            // The business's own route, so the feed is these bookings alone.
            let feed = feed.flatMap { $0.handle == session.handle ? $0 : nil }
                ?? ScheduleCalendarFeed(handle: session.handle, client: verticals.businessClient(handle: session.handle))
            self.feed = feed
            async let rows: Void? = schedule?.reload()
            async let links: Void = feed.load()
            _ = await (rows, links)
        }
    }

    /// The search box and the sheet's facets, over one booking.
    private func matches(_ row: AccountModel.BookingRow) -> Bool {
        filters.matches(
            activity: row.activityName,
            instructors: row.instructors.map(\.name),
            location: row.locationName,
            start: row.startAt?.date,
            isBooked: true
        ) && ScheduleFilters.searchMatches(
            search,
            title: row.title,
            activity: row.activityName,
            instructors: row.instructors.map(\.name)
        )
    }

    /// The business's Schedule: its tab where the host has one, else pushed
    /// over this screen (Sessions Kit), as Android's Kit pushes it.
    private func browse() {
        openSchedule(searching: "")
    }

    /// Booked turned off: the business's whole Schedule, the search kept.
    private func leaveBooked() {
        openSchedule(searching: search)
    }

    private func openSchedule(searching text: String) {
        if router.offers(.schedule) {
            router.showSchedule(searching: text)
        } else {
            // The pushed Schedule takes the search as it appears.
            router.pendingScheduleSearch = text
            showingSchedule = true
        }
    }
}
#endif
