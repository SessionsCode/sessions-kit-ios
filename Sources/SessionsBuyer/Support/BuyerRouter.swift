#if canImport(UIKit)
import Foundation
import Observation
import SessionsModels

/// The white label's tabs. A host that draws the buyer screens without them
/// (Sessions Kit, inside a business's own app) offers none, and the screens
/// leave out the links that would switch to one.
public enum BuyerTab: String, Hashable, Sendable {
    /// `search`: the schedule's search, a tab apart at the bar's trailing end.
    case home, schedule, account, search, debug
}

/// Where the buyer screens ask to go: a tab, a filtered schedule, a session,
/// a product. The white label's `MainTabView` owns one and follows it; each
/// screen reads it from the environment.
@MainActor
@Observable
public final class BuyerRouter {
    public var selection: BuyerTab
    /// The tabs this host has. A link to one it lacks ("See all", "Book
    /// more", a product's Book) is left off the screen that would show it.
    public let tabs: Set<BuyerTab>
    /// When set, the Schedule tab applies this staff-name filter on appear and
    /// clears it. Used by "See all" on the staff sheet to deep-link into a
    /// pre-filtered schedule.
    public var pendingStaffFilter: String?
    /// Like `pendingStaffFilter`, for a notification's `?activity=` link. The
    /// Schedule tab resolves the id to a name once its rows have loaded.
    public var pendingActivityFilter: ID?
    /// When set, the Schedule tab pushes this session's detail and clears it.
    public var pendingSession: ID?
    /// When set, the Schedule tab searches for this and clears it: the
    /// viewer's own schedule's Booked switch turned off, its search kept.
    public var pendingScheduleSearch: String?
    /// When set, Home pushes the products page and clears it: products live
    /// under Home, which the business's own tabs (Home, Schedule, Account)
    /// leave room for.
    public var pendingProducts = false
    /// When set, Account pushes this screen and clears it: an account link
    /// (`/account/purchases`, `/account/settings`…) the app was opened with.
    public var pendingAccountRoute: AccountRoute?
    /// A pass Home's card opened: the Account tab pushes its details once
    /// its purchases have loaded.
    public var pendingHoldingID: ID?
    /// When set, the Products tab opens this pass / membership's sheet once
    /// its catalog has loaded, and clears it (a home pricing-table "Select").
    public var pendingProduct: ID?
    /// With `pendingProduct`: open it straight onto its checkout, for a
    /// caller that has already shown the product.
    public var pendingProductAtCheckout = false
    /// When set, the Schedule tab drops its filters and pushed screens so it
    /// lands on today's sessions, and clears it (a home "scheduleToday" CTA).
    public var pendingScheduleToday = false
    /// The search tab's query: its field (drawn in the tab bar while the
    /// search tab is picked) and its results, the search tab's schedule.
    public var scheduleQuery = ""

    public init(_ selection: BuyerTab, tabs: Set<BuyerTab> = [.home, .schedule, .account]) {
        self.selection = selection
        self.tabs = tabs
    }

    /// Whether this host has `tab` to switch to.
    public func offers(_ tab: BuyerTab) -> Bool { tabs.contains(tab) }

    // Each `show…` does nothing where the host lacks the tab it goes to, so
    // a link that forgot to check `offers(_:)` can't leave a pending request
    // nothing will ever take.

    public func showProducts() {
        guard offers(.home) else { return }
        pendingProducts = true
        selection = .home
    }

    /// The viewer's own schedule here: Account › Schedule, pushed over the
    /// Account tab.
    public func showMySchedule() {
        guard offers(.account) else { return }
        pendingAccountRoute = .schedule
        selection = .account
    }

    /// Where a searched or filtered schedule opens: the search tab where the
    /// host has one (its Schedule tab draws everything), else Schedule.
    public var searchTab: BuyerTab { offers(.search) ? .search : .schedule }

    /// The business's whole Schedule, searched for `text`.
    public func showSchedule(searching text: String) {
        guard offers(.schedule) else { return }
        pendingScheduleSearch = text
        selection = searchTab
    }

    public func showSchedule(filteredByStaff name: String) {
        guard offers(.schedule) else { return }
        pendingStaffFilter = name
        selection = searchTab
    }

    public func showSchedule(filteredByActivity id: ID?) {
        guard offers(.schedule) else { return }
        // No class named: the whole schedule.
        guard id != nil else { selection = .schedule; return }
        pendingActivityFilter = id
        selection = searchTab
    }

    public func showSession(_ id: ID) {
        guard offers(.schedule) else { return }
        pendingSession = id
        selection = .schedule
    }

    public func showProduct(_ id: ID, atCheckout: Bool = false) {
        guard offers(.home) else { return }
        pendingProduct = id
        pendingProductAtCheckout = atCheckout
        showProducts()
    }

    public func showScheduleToday() {
        guard offers(.schedule) else { return }
        pendingScheduleToday = true
        selection = .schedule
    }
}
#endif
