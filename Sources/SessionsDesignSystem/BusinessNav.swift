#if canImport(UIKit)
import SwiftUI

/// A page of a business's own nav. The buyer apps' pages are the web's
/// business header nav (Home, Schedule, Account;
/// `useBusinessPublicNavItems`), plus the pages that sit under one of them
/// (the products page, under Home: the web has no products tab, since the
/// storefront is the home page's products block, so here it is only ever a
/// breadcrumb under Home). A host with pages of its own (Sessions Business:
/// Home, Schedule, Customers, Reports, Account) makes its own with
/// ``init(id:title:systemImage:parentID:)`` and hands them to
/// ``BusinessNav/pages``.
///
/// Two pages are the same page when their `id`s match.
public struct BusinessNavPage: Hashable, Sendable, Identifiable {
    public let id: String
    /// The page's name in the business's nav (the menu's rows).
    public let title: String
    /// The row's symbol; filled on the page you're on.
    public let systemImage: String
    /// The `id` of the top-level page this one sits under, for a page that
    /// isn't one.
    public let parentID: String?
    /// The page's own key image, drawn in the symbol's place (a session's
    /// poster, the person who leads it, or its cover).
    public let art: Art?

    /// A page's key image, in the space of a row's symbol.
    public enum Art: Hashable, Sendable {
        /// Portrait key art (a show's or film's poster).
        case poster(URL)
        /// Who leads it: their photo, else their initials.
        case person(name: String, url: URL?)
        /// A landscape cover, cropped square.
        case cover(URL)
    }

    public init(id: String, title: String, systemImage: String, parentID: String? = nil, art: Art? = nil) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.parentID = parentID
        self.art = art
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public static var home: Self {
        Self(id: "home", title: L10n.string("businessNav.home"), systemImage: "house")
    }

    public static var schedule: Self {
        Self(id: "schedule", title: L10n.string("businessNav.schedule"), systemImage: "calendar")
    }

    public static var account: Self {
        Self(id: "account", title: L10n.string("businessNav.account"), systemImage: "person.crop.circle")
    }

    /// Sessions Go's Discover tab, in the app's own nav (``BusinessNav/sessions(pages:open:)``).
    /// The host names it, as it names its other tabs.
    public static func discover(title: String) -> Self {
        Self(id: "discover", title: title, systemImage: "sparkles")
    }

    /// The passes and memberships page, under Home. The nav calls it
    /// "Shop" on every host, whatever the page itself is titled.
    public static var shop: Self {
        Self(id: "shop", title: L10n.string("businessNav.shop"), systemImage: "bag", parentID: "home")
    }

    /// The buyer apps' pages, in the web's order — what a ``BusinessNav``
    /// lists unless its host names its own.
    public static var topLevel: [Self] { [.home, .schedule, .account] }

    /// The page another business of the brand opens on when you switch to it
    /// from this one, so you stay where you were: its Shop from the Shop, its
    /// Schedule from the Schedule or a session, its Account from the Account,
    /// else its Home — as the web keeps the path.
    public var switchLanding: Self {
        if id == Self.shop.id { return .shop }
        if id == Self.schedule.id || parentID == Self.schedule.id { return .schedule }
        if id == Self.account.id || parentID == Self.account.id { return .account }
        return .home
    }
}

/// One more row at the foot of the business's nav menu, under its pages:
/// something that leaves the business's pages rather than moving between
/// them (Sessions Business's "Switch business").
public struct BusinessNavAction: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let perform: @MainActor () -> Void

    public init(id: String, title: String, systemImage: String, perform: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.perform = perform
    }
}

/// The businesses of the organization a business belongs to (a brand's
/// franchises: TREMBLE Ottawa, TREMBLE Miami), under the business's pages in
/// its nav menu so its name doubles as the switcher between them — one row,
/// "All TREMBLE locations", opening a nested menu: "View all" (the brand's
/// page), then the businesses — as the web's header menu.
public struct BusinessNavPlaces {
    /// One business of the organization, or the organization's own page.
    public struct Place: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        /// What tells it apart: its city, or "3 locations".
        public let detail: String?
        /// A short marker beside the detail, e.g. "Near you".
        public let badge: String?
        /// The business's avatar, which its row in the nested menu always
        /// shows (a pin while it loads, or when it has none).
        public let iconURL: URL?
        /// The business whose pages these are.
        public let isCurrent: Bool
        /// A smaller heading it's listed under ("Florida, United States"),
        /// when the organization's businesses span more than one region.
        public let group: String?

        public init(
            id: String,
            name: String,
            detail: String?,
            badge: String? = nil,
            iconURL: URL? = nil,
            isCurrent: Bool,
            group: String? = nil
        ) {
            self.id = id
            self.name = name
            self.detail = detail
            self.badge = badge
            self.iconURL = iconURL
            self.isCurrent = isCurrent
            self.group = group
        }
    }

    /// The organization's own page ("All TREMBLE locations"): the section's
    /// one row, which opens the nested menu, whose "View all" opens it.
    public let all: Place?
    /// The businesses, by region when they span more than one.
    public let places: [Place]
    /// Opens a place other than the current one, on `landing` — the page
    /// the menu was opened from, as another business has it
    /// (``BusinessNavPage/switchLanding``); the brand's page ignores it.
    public let open: @MainActor (_ place: Place, _ landing: BusinessNavPage) -> Void

    /// The brand's name, for the sheet's title ("TREMBLE locations").
    public let organizationName: String?

    public init(
        all: Place?,
        places: [Place],
        organizationName: String? = nil,
        open: @escaping @MainActor (_ place: Place, _ landing: BusinessNavPage) -> Void
    ) {
        self.all = all
        self.places = places
        self.organizationName = organizationName
        self.open = open
    }

    /// Past this many businesses the brand's row opens a searchable sheet
    /// instead of a nested menu, which would scroll off the screen. The web
    /// and Android use the same number.
    public static let sheetThreshold = 6

    /// Whether the brand's row opens the sheet (more than
    /// ``sheetThreshold`` businesses) rather than the nested menu.
    public var usesSheet: Bool { places.count > Self.sheetThreshold }

    /// The businesses matching `query` (by name, city or count, and region),
    /// in order; all of them for an empty query.
    public func places(matching query: String) -> [Place] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return places }
        return places.filter { place in
            [place.name, place.detail, place.group].compactMap { $0 }.contains {
                $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    /// The businesses in the nested menu's sections: one per region heading
    /// (in order), or one untitled section when they share a region.
    public var sections: [(title: String?, places: [Place])] { Self.sections(places) }

    /// `places` in sections, one per region heading, in order.
    public static func sections(_ places: [Place]) -> [(title: String?, places: [Place])] {
        var sections: [(title: String?, places: [Place])] = []
        for place in places {
            if let last = sections.last, last.title == place.group {
                sections[sections.count - 1].places.append(place)
            } else {
                sections.append((title: place.group, places: [place]))
            }
        }
        return sections
    }
}

/// The business every page inside it names in its bar, and how the host
/// moves between its pages. A host puts it in the environment over the
/// business's pages (`.environment(\.businessNav, …)`); each page then
/// takes ``SwiftUI/View/businessNavTitle(_:pageTitle:shown:hasBackButton:barActions:namesPageInPill:onReselect:)``,
/// and the home page's profile header makes the business's name open the
/// same menu. Without one in the environment none of it draws, so screens
/// shared with hosts that have no business chrome (Sessions Kit) stay as
/// they were.
public struct BusinessNav {
    public let name: String
    public let iconURL: URL?
    public let iconThumbHash: String?
    /// What leads the pill and the menu's head: the business's icon, or the
    /// Sessions mark for an app's own pages.
    public let mark: BrandTitleMark
    /// The pill is the mark alone while the page's large title is on screen,
    /// and takes the page's name beside the mark once that title has
    /// scrolled under the bar — never the app's: the mark already says
    /// whose it is. For an app's own tab pages, whose large title is the
    /// page's whole heading (Sessions Go's Discover, Schedule and Account);
    /// a business's pages always name the business, over the page.
    public let markOnlyUnderLargeTitle: Bool
    /// The business's brand. The pill and its menu wear it themselves, so
    /// they're in the business's colours even where the bar sits outside
    /// the host's branded content (Go's business page brands its content,
    /// not the bar).
    public let brand: BrandTheme?
    /// The top-level pages the menu lists, in order; the buyer apps' by
    /// default.
    public let pages: [BusinessNavPage]
    /// A line under the business's name at the menu's head (Sessions
    /// Business: the staff member's standing there).
    public let caption: String?
    /// Rows under the pages, after a divider; none by default.
    public let actions: [BusinessNavAction]
    /// The way out of the business to the app's own home ("Sessions Go"),
    /// the menu's last row, under everything of the business's — never in
    /// an app that is the business's own.
    public let home: BusinessNavAction?
    /// The organization's businesses: one row under the pages, opening a
    /// nested menu of them.
    public let places: BusinessNavPlaces?
    /// The host moves to `page`: switches tab, pops back or pushes it.
    public let open: @MainActor (BusinessNavPage) -> Void

    public init(
        name: String,
        iconURL: URL?,
        iconThumbHash: String? = nil,
        brand: BrandTheme? = nil,
        pages: [BusinessNavPage] = BusinessNavPage.topLevel,
        caption: String? = nil,
        actions: [BusinessNavAction] = [],
        home: BusinessNavAction? = nil,
        places: BusinessNavPlaces? = nil,
        open: @escaping @MainActor (BusinessNavPage) -> Void
    ) {
        self.name = name
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
        self.mark = .icon(iconURL, thumbHash: iconThumbHash)
        self.markOnlyUnderLargeTitle = false
        self.brand = brand
        self.pages = pages
        self.caption = caption
        self.actions = actions
        self.home = home
        self.places = places
        self.open = open
    }

    private init(sessionsPages pages: [BusinessNavPage], open: @escaping @MainActor (BusinessNavPage) -> Void) {
        name = "Sessions"
        iconURL = nil
        iconThumbHash = nil
        mark = .sessions
        markOnlyUnderLargeTitle = true
        brand = nil
        self.pages = pages
        caption = nil
        actions = []
        home = nil
        places = nil
        self.open = open
    }

    /// An app's own nav over its tab pages — Sessions Go's Discover,
    /// Schedule and Account: the Sessions mark leads each page's bar, and
    /// the page's name comes in beside it once its large title scrolls
    /// away; pressed, it lists the tabs. `open` switches tab.
    public static func sessions(
        pages: [BusinessNavPage],
        open: @escaping @MainActor (BusinessNavPage) -> Void
    ) -> Self {
        Self(sessionsPages: pages, open: open)
    }

    /// Whether the pill shows its words beside the mark: always on a
    /// business's page; on an app's own tab page only once its large title
    /// has gone under the bar. The mark alone opens a menu headed by the
    /// name instead, so the menu still says whose it is.
    func showsName(largeTitleGone: Bool) -> Bool {
        !markOnlyUnderLargeTitle || largeTitleGone
    }

    /// The pill's words beside the mark on `page`: a business's name over
    /// the page's (`subtitle`), or on an app's own tab page the page's name
    /// alone, so "Sessions" isn't repeated on every tab.
    func pillWords(page: String, subtitle: String?) -> (name: String, subtitle: String?) {
        markOnlyUnderLargeTitle ? (page, nil) : (name, subtitle)
    }
}

public extension BusinessNav {
    /// The same business and rows, with its pages opened by `open` instead:
    /// for a tab that handles some of them in its own stack.
    func opening(_ open: @escaping @MainActor (BusinessNavPage) -> Void) -> BusinessNav {
        BusinessNav(
            name: name,
            iconURL: iconURL,
            iconThumbHash: iconThumbHash,
            brand: brand,
            pages: pages,
            caption: caption,
            actions: actions,
            home: home,
            places: places,
            open: open
        )
    }
}

public extension BusinessNavAction {
    /// Sessions Go's way back to its own home, out of the business: the
    /// business nav menu's last row ("Sessions Go", with Go's mark subdued).
    static func sessionsGo(_ perform: @escaping @MainActor () -> Void) -> Self {
        Self(id: "sessionsGo", title: L10n.string("businessNav.sessionsGo"), systemImage: "arrow.up.right", perform: perform)
    }
}

private extension View {
    /// Draws in `brand` when there is one, else the inherited brand.
    @ViewBuilder
    func navBrand(_ brand: BrandTheme?) -> some View {
        if let brand {
            self.brandTheme(brand).tint(brand.accentTextColor)
        } else {
            self
        }
    }
}

public extension EnvironmentValues {
    /// The business the current pages belong to; see ``BusinessNav``.
    @Entry var businessNav: BusinessNav? = nil
}

public extension View {
    /// Puts the business's brand pill (``BusinessBrandTitle``) at the bar's
    /// leading edge of a page inside the business. Pressed, it opens the
    /// business's nav: its pages, with `current` marked (under its parent
    /// for a page like the products page — the page's breadcrumb), each one
    /// tap away.
    ///
    /// On a page other than Home, the page's name is its large title; once
    /// that scrolls away the bar shows no title of its own — the pill takes
    /// the page's name as its second line ("Still Water Yoga / Schedule"),
    /// so the bar holds the pill and at most one action.
    ///
    /// The pill is capped to the bar's room: its margins, a back button when
    /// `hasBackButton`, and `barActions` trailing buttons (the page's one
    /// action, or none on Home). Past the cap the name truncates, so no
    /// button folds into a "…" menu.
    ///
    /// `shown` hides the pill while the page names the business itself (the
    /// home page's profile header, until it scrolls under the bar). Picking
    /// the current page again calls `onReselect` (the home page scrolls back
    /// to its top), else just closes the menu.
    ///
    /// `pageTitle` is the page's own heading (its large title), which the
    /// pill's second line repeats once it has scrolled away; it defaults to
    /// the page's name in the nav.
    ///
    /// `namesPageInPill` is for a page whose search box is pinned in the
    /// bar (Schedule): it keeps an inline bar with no large title to hand
    /// over from, so the pill carries the page's name from the start.
    ///
    /// `headingGone` is for a page that draws its own heading in its body
    /// rather than a bar's large title (a session's page, whose title sits
    /// under its photo): the bar stays inline, and once the page says its
    /// heading has gone under the bar the pill becomes the page's in small —
    /// the business's mark, the page's title, and `pageSubtitle` under it
    /// (a session's day and time) — and still opens the business's nav.
    func businessNavTitle(
        _ current: BusinessNavPage,
        pageTitle: String? = nil,
        shown: Bool = true,
        hasBackButton: Bool = true,
        barActions: Int = 1,
        namesPageInPill: Bool = false,
        headingGone: Bool? = nil,
        pageSubtitle: String? = nil,
        onReselect: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(BusinessNavTitle(
            current: current,
            pageTitle: pageTitle,
            shown: shown,
            hasBackButton: hasBackButton,
            barActions: barActions,
            namesPageInPill: namesPageInPill,
            headingGone: headingGone,
            pageSubtitle: pageSubtitle,
            onReselect: onReselect
        ))
    }
}

/// The bar's metrics the pill is capped by.
enum BusinessNavBar {
    /// The bar's inset at each edge.
    static let margin: CGFloat = SessionsSpacing.lg
    /// A bar button's glass circle.
    static let button: CGFloat = 44
    /// The gap between neighbouring bar items.
    static let gap: CGFloat = SessionsSpacing.md
    /// How far a page scrolls before its large title has left the screen.
    static let largeTitleHeight: CGFloat = 52

    /// Whether a page scrolled `offset` points from its top has put its
    /// large title under the bar. `reach` is how far the page can scroll at
    /// all: a page too short to scroll the whole `largeTitleHeight` (Go's
    /// signed-in Account) has folded its title away once it reaches its end,
    /// and a page that barely scrolls (24 pt or less) keeps the full height,
    /// so a rubber-band nudge never counts.
    static func largeTitleScrolledAway(offset: CGFloat, reach: CGFloat) -> Bool {
        let threshold = reach > 24 ? min(largeTitleHeight, reach - 1) : largeTitleHeight
        return offset > threshold
    }

    /// The widest the pill may be on a bar `width` wide.
    static func pillCap(width: CGFloat, hasBackButton: Bool, barActions: Int) -> CGFloat {
        // The empty principal item every page under the pill keeps (so the
        // bar draws no inline title) still takes a slot, with a gap each
        // side: without it a long name filled the bar to its last point and
        // the bar folded every item, the pill too, into a "…" menu.
        var reserved = 2 * margin + 2 * gap + 1
        if hasBackButton { reserved += button + gap }
        if barActions > 0 { reserved += CGFloat(barActions) * button + gap }
        return max(120, width - reserved)
    }
}

private struct BusinessNavTitle: ViewModifier {
    @Environment(\.businessNav) private var nav
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandTheme) private var brand
    let current: BusinessNavPage
    let pageTitle: String?
    let shown: Bool
    let hasBackButton: Bool
    let barActions: Int
    let namesPageInPill: Bool
    let headingGone: Bool?
    let pageSubtitle: String?
    let onReselect: (@MainActor () -> Void)?
    /// The page's nav menu: opened from the bar's pill, or from the profile
    /// header's name (which reads it from the environment).
    @State private var menu = BusinessNavMenuState()
    /// The page has scrolled its large title away.
    @State private var scrolled = false
    /// The page has started to leave the screen (see `onPageLeaving`).
    @State private var leaving = false
    @State private var pageWidth: CGFloat = 0
    /// Where the pill is on screen, for the menu to grow out of, read at
    /// the tap. Not its `.global`
    /// frame: the bar builds the item more than once, and a copy out of any
    /// window reports (0, 0) — after a long scroll that report came last, and
    /// the card opened in the corner, behind the bar.
    @State private var pillProbe = WindowFrameProbe()

    private var cap: CGFloat? {
        guard pageWidth > 0 else { return nil }
        return BusinessNavBar.pillCap(width: pageWidth, hasBackButton: hasBackButton, barActions: barActions)
    }

    /// A page that draws its own heading shows itself in the pill once
    /// that heading has gone: its title over its subtitle.
    private var showsPageItself: Bool {
        headingGone == true && pageTitle != nil
    }

    private func pillWords(_ nav: BusinessNav) -> (name: String, subtitle: String?) {
        if showsPageItself { return (pageTitle ?? nav.name, subtitle) }
        return nav.pillWords(page: pageTitle ?? current.title, subtitle: subtitle)
    }

    private func showsName(_ nav: BusinessNav) -> Bool {
        nav.showsName(largeTitleGone: scrolled)
    }

    private var subtitle: String? {
        if headingGone != nil { return showsPageItself ? pageSubtitle : nil }
        return current == .home || !(scrolled || namesPageInPill) ? nil : pageTitle ?? current.title
    }

    func body(content: Content) -> some View {
        if let nav {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    // The large title has scrolled off: it sits in the top
                    // `largeTitleHeight` of the content, under the bar. A
                    // page too short to scroll that far (Go's Account) has
                    // folded its title away once it reaches its end.
                    BusinessNavBar.largeTitleScrolledAway(
                        offset: geometry.contentOffset.y + geometry.contentInsets.top,
                        reach: geometry.contentSize.height + geometry.contentInsets.top
                            + geometry.contentInsets.bottom - geometry.containerSize.height
                    )
                } action: { _, isScrolled in
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86)) {
                        scrolled = isScrolled
                    }
                }
                .modifier(PageTitleInPill(enabled: current != .home, large: !namesPageInPill && headingGone == nil))
                .environment(\.businessNavMenuState, menu)
                .overlay {
                    BusinessNavDropdownLayer(nav: nav, state: menu)
                }
                // The page starts to leave — the back button, an edge swipe,
                // or a session page pulled down to zoom back into its row:
                // the menu goes rather than riding the page out, and the
                // pill fades rather than staying behind in the bar (the
                // system bar doesn't travel with the page).
                .onPageLeaving { isLeaving in
                    if isLeaving { menu.close() }
                    leaving = isLeaving
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        let words = pillWords(nav)
                        BusinessBrandTitle(
                            name: words.name,
                            mark: nav.mark,
                            showsName: showsName(nav),
                            maxWidth: cap,
                            opensMenu: true,
                            subtitle: words.subtitle
                        ) {
                            // The name is right above the card: no business
                            // row — unless the pill is the mark alone.
                            menu.toggle(from: pillProbe.frame ?? .zero, current: current, showsBusiness: !showsName(nav), onReselect: onReselect)
                        }
                        .background { WindowFrameReader(probe: pillProbe) }
                        .navBrand(nav.brand)
                        // Showing the page, it still opens the business's
                        // pages: VoiceOver hears whose.
                        .modifier(PillSpokenName(name: showsPageItself ? [nav.name, pageTitle, pageSubtitle].compactMap { $0 }.joined(separator: ", ") : nil))
                        .businessBarTitleReveal(shown && !leaving)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        } else {
            content
        }
    }
}

public extension View {
    /// Calls `action(true)` as soon as the page this is on starts to leave
    /// the screen (UIKit's `viewWillDisappear`), not once it has gone: at the
    /// start of an interactive pop or zoom dismissal, while SwiftUI's
    /// `onDisappear` waits for the end. `action(false)` when it comes back,
    /// a cancelled swipe included.
    ///
    /// For what sits in the system bar, which stays put while the page is
    /// pulled away: fade it out rather than leave it behind.
    func onPageLeaving(_ action: @escaping @MainActor (Bool) -> Void) -> some View {
        background { PageLeavingObserver(action: action) }
    }
}

private struct PageLeavingObserver: UIViewControllerRepresentable {
    let action: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.action = action
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.action = action
    }

    final class Controller: UIViewController {
        var action: (@MainActor (Bool) -> Void)?
        private var leaving = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isHidden = true
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard leaving else { return }
            leaving = false
            action?(false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            leaving = true
            action?(true)
        }
    }
}

/// A view's frame in its window, read when asked rather than tracked. The
/// bar can build a toolbar item more than once, a copy kept out of any
/// window among them: the one in a window is the one on screen.
@MainActor
final class WindowFrameProbe {
    private final class Weak {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }

    private var views: [Weak] = []

    fileprivate func add(_ view: UIView) {
        views.removeAll { $0.view == nil || $0.view === view }
        views.append(Weak(view))
    }

    /// Nil while no copy is on screen.
    var frame: CGRect? {
        guard let view = views.last(where: { $0.view?.window != nil })?.view else { return nil }
        return view.convert(view.bounds, to: nil)
    }
}

/// Puts a ``WindowFrameProbe`` on the view it's the background of.
private struct WindowFrameReader: UIViewRepresentable {
    let probe: WindowFrameProbe

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        probe.add(view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

/// The pill's spoken name, when what it shows doesn't say the business.
private struct PillSpokenName: ViewModifier {
    let name: String?

    func body(content: Content) -> some View {
        if let name {
            content.accessibilityLabel(name)
        } else {
            content
        }
    }
}

/// The page's business nav menu: whether it's open, and what opened it.
/// Kept after it closes, so the card shrinks back into where it came from.
@MainActor
@Observable
public final class BusinessNavMenuState {
    public private(set) var isOpen = false
    /// The view the menu grows out of, in global coordinates.
    private(set) var anchor: CGRect = .zero
    private(set) var current: BusinessNavPage = .home
    /// Head the menu with the business's mark and name (not when the
    /// business's name itself opened it).
    private(set) var showsBusiness = true
    private(set) var onReselect: (@MainActor () -> Void)?

    public init() {}

    public func toggle(
        from anchor: CGRect,
        current: BusinessNavPage,
        showsBusiness: Bool,
        onReselect: (@MainActor () -> Void)? = nil
    ) {
        guard !isOpen else { return close() }
        self.anchor = anchor
        self.current = current
        self.showsBusiness = showsBusiness
        self.onReselect = onReselect
        isOpen = true
    }

    public func close() {
        isOpen = false
    }
}

public extension EnvironmentValues {
    /// The page's business nav menu, for a view on the page that opens it
    /// (the profile header's name).
    @Entry var businessNavMenuState: BusinessNavMenuState? = nil
}

/// The business nav menu as a card that grows out of what opened it — the
/// bar's pill, or the profile header's name — rather than a system popover,
/// which zooms from wherever the system picks. Drawn over the page, under
/// the bar's own items; a tap anywhere else closes it.
private struct BusinessNavDropdownLayer: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let nav: BusinessNav
    let state: BusinessNavMenuState
    /// The card's width as last laid out, for keeping it on screen.
    @State private var cardWidth: CGFloat = 280

    private static let gap: CGFloat = SessionsSpacing.sm

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let x = min(
                max(SessionsSpacing.sm, state.anchor.minX - origin.x),
                max(SessionsSpacing.sm, proxy.size.width - cardWidth - SessionsSpacing.sm)
            )
            let y = state.anchor.maxY - origin.y + Self.gap
            ZStack(alignment: .topLeading) {
                if state.isOpen {
                    // Anywhere off the card closes it.
                    Color.black.opacity(0.0001)
                        .contentShape(Rectangle())
                        .onTapGesture { state.close() }
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if state.isOpen {
                        // As wide as its longest row needs, up to the
                        // screen less its margins; it shifts left to fit.
                        card(maxWidth: proxy.size.width - 2 * SessionsSpacing.sm)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
                            .transition(cardTransition)
                    }
                }
                .padding(.leading, x)
                .padding(.top, y)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .animation(
            reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.82),
            value: state.isOpen
        )
    }

    /// Grows out of its top-leading corner, where the name that opened it
    /// sits, and shrinks back into it.
    private var cardTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .scale(scale: 0.3, anchor: .topLeading)
                .combined(with: .opacity)
                .combined(with: .offset(y: -6)),
            removal: .scale(scale: 0.6, anchor: .topLeading).combined(with: .opacity)
        )
    }

    private func card(maxWidth: CGFloat) -> some View {
        let theme = nav.brand ?? brand
        let shape = RoundedRectangle(cornerRadius: BusinessNavMenu.cardRadius(theme.radii), style: .continuous)
        return BusinessNavMenu(nav: nav, current: state.current, showsBusiness: state.showsBusiness, onSelect: { page in
            let reselect = state.onReselect
            let current = state.current
            state.close()
            if page == current {
                reselect?()
            } else {
                nav.open(page)
            }
        }, onAction: { action in
            state.close()
            action.perform()
        }, onPlace: { place, places in
            let landing = state.current.switchLanding
            state.close()
            if !place.isCurrent { places.open(place, landing) }
        })
        .modifier(BusinessNavMenuWidth(max: maxWidth))
        .navBrand(nav.brand)
        .background {
            // Near-solid: the menu reads as a surface of its own, not the
            // page showing through glass.
            ZStack {
                shape.fill(.thickMaterial)
                shape.fill(theme.surfacePrimaryBackground.opacity(0.88))
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.16), radius: 24, y: 10)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { state.close() }
    }
}

/// A page's key image in a menu row, the size of the rows' symbols: a
/// poster as a small portrait card, a person as their round avatar, a
/// cover as a rounded square.
private struct BusinessNavPageArt: View {
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 24
    let art: BusinessNavPage.Art

    var body: some View {
        switch art {
        case .person(let name, let url):
            Avatar(name: name, url: url, size: side)
        case .poster(let url):
            // A poster's 2:3, as tall as the row's symbols are wide plus a
            // little, so it reads as a poster rather than a smudge.
            picture(url, width: side * 0.78, height: side * 1.17, radius: 3)
        case .cover(let url):
            picture(url, width: side, height: side, radius: 5)
        }
    }

    private func picture(_ url: URL, width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return RemoteImage(url: url, pointSize: max(width, height)) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                Color.primary.opacity(0.08)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5) }
    }
}

/// The menu card's width: what its widest row needs on one line (a
/// session's long name, or rows grown with Dynamic Type), at least 260pt,
/// at most `max` (the screen less its margins), where a long row truncates.
private struct BusinessNavMenuWidth: ViewModifier {
    let max: CGFloat

    func body(content: Content) -> some View {
        ClampedIdealWidth(min: 260, max: Swift.max(260, max)) { content }
    }
}

/// Lays its one child out at its ideal width, clamped to `min...max`.
private struct ClampedIdealWidth: Layout {
    let min: CGFloat
    let max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let width = Swift.min(Swift.max(child.sizeThatFits(.unspecified).width, min), max)
        return CGSize(width: width, height: child.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// A page under the pill names itself with a large title, and the bar
/// shows no inline title once it scrolls away: the pill's second line
/// carries the page's name instead. A page with a pinned search box keeps
/// an inline bar (`large` false), with the name in the pill throughout.
private struct PageTitleInPill: ViewModifier {
    let enabled: Bool
    let large: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .navigationBarTitleDisplayMode(large ? .large : .inline)
                .toolbar {
                    // Takes the inline title's place, empty: the pill names
                    // the page in the bar.
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                }
        } else {
            content
        }
    }
}

/// The business's nav, in the brand pill's popover: the business at the
/// head, then its pages — the page you're on marked, and a page under
/// another (the products page) shown indented beneath it, so the menu
/// doubles as the page's breadcrumb.
struct BusinessNavMenu: View {
    /// The rows' inset from the card's edge.
    static let rowInset: CGFloat = SessionsSpacing.sm

    /// The card's corner: the brand's card corner, at least an iOS menu's
    /// for a rounded brand; square for a square one. The rows' corner is
    /// this less `rowInset`, so the two are concentric.
    static func cardRadius(_ radii: BrandRadii) -> CGFloat {
        radii.card <= 0 ? 0 : max(radii.card, 22)
    }

    @Environment(\.brandTheme) private var brand
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let nav: BusinessNav
    let current: BusinessNavPage
    var showsBusiness = true
    let onSelect: @MainActor (BusinessNavPage) -> Void
    var onAction: @MainActor (BusinessNavAction) -> Void = { $0.perform() }
    /// The brand's businesses' avatars, loaded as the card opens so the
    /// nested menu (a native `Menu`, which only draws a `UIImage`) has them.
    @State private var placeIcons = BusinessNavPlaceIcons()
    /// Where host-relative avatar paths (`/assets/images/…`) load from.
    @Environment(\.sessionsAssetOrigin) private var assetOrigin
    /// The brand's sheet, for a brand past ``BusinessNavPlaces/sheetThreshold``.
    @State private var showsPlacesSheet = false
    @Environment(\.displayScale) private var displayScale
    /// A place from the organization's section; the current one only closes.
    var onPlace: @MainActor (BusinessNavPlaces.Place, BusinessNavPlaces) -> Void = { place, places in
        if !place.isCurrent { places.open(place, .home) }
    }

    private var rows: [(page: BusinessNavPage, depth: Int)] {
        nav.pages.flatMap { page -> [(page: BusinessNavPage, depth: Int)] in
            var rows = [(page: page, depth: 0)]
            if current.parentID == page.id { rows.append((page: current, depth: 1)) }
            return rows
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsBusiness {
                HStack(spacing: SessionsSpacing.sm + 2) {
                    nav.mark.view(name: nav.name, size: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nav.name)
                            .font(SessionsTypography.rowTitleStrong)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let caption = nav.caption {
                            Text(caption)
                                .font(SessionsTypography.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
                .padding(.top, SessionsSpacing.lg)
                .padding(.bottom, SessionsSpacing.md)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Divider()
                    .padding(.horizontal, SessionsSpacing.lg)
            }

            VStack(spacing: 2) {
                ForEach(rows, id: \.page) { row in
                    rowButton(row.page, depth: row.depth)
                }
            }
            .padding(Self.rowInset)

            if !nav.actions.isEmpty {
                Divider()
                    .padding(.horizontal, SessionsSpacing.lg)
                VStack(spacing: 2) {
                    ForEach(nav.actions) { action in
                        actionButton(action)
                    }
                }
                .padding(Self.rowInset)
            }

            if let places = nav.places, let all = places.all {
                Divider()
                    .padding(.horizontal, SessionsSpacing.lg)
                placesMenu(all, places)
                    .padding(Self.rowInset)
                    .task(id: placeIconURLs(places)) {
                        await placeIcons.load(placeIconURLs(places), origin: assetOrigin, scale: displayScale)
                    }
            }

            if let home = nav.home {
                // Under everything of the business's: the way out of it, to
                // the app's own home.
                Divider()
                    .padding(.horizontal, SessionsSpacing.lg)
                homeButton(home)
                    .padding(Self.rowInset)
            }
        }
    }

    /// "Sessions Go": Go's mark, subdued (it is the app's way out, not the
    /// business's own), the words, and the arrow that says it leaves.
    private func homeButton(_ action: BusinessNavAction) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                SubduedSessionsMark(size: 20)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 24)
                    .accessibilityHidden(true)
                Text(action.title)
                    .font(SessionsTypography.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: action.systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, SessionsSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The organization's one row — "All TREMBLE locations", its count and
    /// a chevron — opening a nested menu: "View all" (the brand's page),
    /// then each business, under its region ("Ontario, Canada") when they
    /// span more than one, the current one checked.
    /// The avatars the brand's rows draw: the business's own (for "All
    /// TREMBLE locations" and "View all"), then each business's.
    private func placeIconURLs(_ places: BusinessNavPlaces) -> [URL] {
        ([nav.iconURL] + places.places.map(\.iconURL)).compactMap { $0 }
    }

    /// The business's own avatar, once loaded, for the brand's rows.
    private var allIcon: UIImage? {
        nav.iconURL.flatMap { placeIcons.image(for: $0) }
    }

    @ViewBuilder
    private func placesMenu(_ all: BusinessNavPlaces.Place, _ places: BusinessNavPlaces) -> some View {
        if places.usesSheet {
            // Too many for a menu: a searchable sheet.
            Button {
                showsPlacesSheet = true
            } label: {
                placeRow(all, trailing: "chevron.right")
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showsPlacesSheet) {
                BusinessNavPlacesSheet(all: all, allIconURL: nav.iconURL, places: places, icons: placeIcons) { place in
                    showsPlacesSheet = false
                    onPlace(place, places)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        } else {
            placesNestedMenu(all, places)
                // A native menu builds its rows once; read here, the count
                // rebuilds it as each avatar arrives.
                .id(placeIcons.loaded)
        }
    }

    private func placesNestedMenu(_ all: BusinessNavPlaces.Place, _ places: BusinessNavPlaces) -> some View {
        Menu {
            Button {
                onPlace(all, places)
            } label: {
                // Title, then subtitle, then image: a menu row's three parts.
                Text(L10n.string("businessNav.viewAll"))
                if let detail = all.detail { Text(detail) }
                if let icon = allIcon {
                    Image(uiImage: icon)
                } else {
                    Image(systemName: "square.grid.2x2")
                }
            }
            ForEach(Array(places.sections.enumerated()), id: \.offset) { _, section in
                Section {
                    ForEach(section.places) { place in
                        // A toggle, so the business you're at carries the
                        // menu's own checkmark; choosing it only closes.
                        Toggle(isOn: Binding(get: { place.isCurrent }, set: { _ in onPlace(place, places) })) {
                            Text(place.name)
                            if let line = Self.placeLine(place) { Text(line) }
                            // The business's avatar; a pin until it loads,
                            // or for a business without one.
                            if let icon = place.iconURL.flatMap({ placeIcons.image(for: $0) }) {
                                Image(uiImage: icon)
                            } else {
                                Image(systemName: "mappin.circle")
                            }
                        }
                    }
                } header: {
                    if let title = section.title { Text(title) }
                }
            }
        } label: {
            placeRow(all, trailing: "chevron.right")
        }
        .menuIndicator(.hidden)
        // "View all" first even when the menu opens upward.
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityHint(Text(L10n.string("businessNav.viewAll")))
    }

    /// A business's line in the nested menu: its city or count, and "Near
    /// you" when it is.
    static func placeLine(_ place: BusinessNavPlaces.Place) -> String? {
        let parts = [place.detail, place.badge].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The section's row: a glyph, the name over its detail, and the
    /// chevron that says it opens more.
    private func placeRow(_ place: BusinessNavPlaces.Place, trailing: String) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            // The business's own avatar (the pill's), the brand's grid
            // glyph only when it has none.
            Group {
                if let icon = allIcon {
                    Image(uiImage: icon)
                } else {
                    Image(systemName: "square.grid.2x2")
                        .font(.body.weight(.medium))
                }
            }
            .frame(minWidth: 24)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name)
                    .font(SessionsTypography.rowTitle)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                if let detail = place.detail, !detail.isEmpty {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: trailing)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, place.detail == nil ? 0 : SessionsSpacing.xs)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func actionButton(_ action: BusinessNavAction) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                Image(systemName: action.systemImage)
                    .font(.body.weight(.medium))
                    .frame(minWidth: 24)
                    .accessibilityHidden(true)
                Text(action.title)
                    .font(SessionsTypography.rowTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, SessionsSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rowButton(_ page: BusinessNavPage, depth: Int) -> some View {
        let isCurrent = page == current
        // The parent of the page you're on: part of where you are, not it.
        let onTrail = current.parentID == page.id
        // Concentric with the card: its corner less the rows' inset.
        let shape = RoundedRectangle(
            cornerRadius: max(Self.cardRadius(brand.radii) - Self.rowInset, 0),
            style: .continuous
        )
        return Button {
            onSelect(page)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                if depth > 0 {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                Group {
                    if let art = page.art {
                        BusinessNavPageArt(art: art)
                    } else {
                        Image(systemName: page.systemImage)
                            .symbolVariant(isCurrent ? .fill : .none)
                            .font(.body.weight(.medium))
                    }
                }
                .frame(minWidth: 24)
                .accessibilityHidden(true)
                Text(page.title)
                    .font(isCurrent || onTrail ? SessionsTypography.rowTitleStrong : SessionsTypography.rowTitle)
                    // One line: a page with a long name of its own (a
                    // session, indented under Schedule) truncates rather
                    // than stacking three lines in a 280pt card. Its full
                    // name is the page's heading, and VoiceOver's label.
                    // At accessibility sizes it wraps, as Dynamic Type asks.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(isCurrent ? brand.accentTextColor : Color.primary)
            .padding(.horizontal, SessionsSpacing.md)
            .frame(minHeight: 44)
            .contentShape(shape)
            .background {
                if isCurrent {
                    shape.fill(brand.accentTextColor.opacity(0.1))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.title)
        // The breadcrumb, spoken: the parent row holds the page you're on.
        .accessibilityValue(onTrail ? L10n.string("businessNav.containsCurrent") : "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
#endif

#if canImport(UIKit)
public extension EnvironmentValues {
    /// Bumped when a page asks its scroll view back to the top: picking the
    /// page you're already on in its nav menu. See
    /// ``SwiftUI/View/scrollsToTopOnRequest()``.
    @Entry var scrollToTopRequest: Int = 0
}

public extension View {
    /// On a tab page's scroll view: glides back to its top (its large title
    /// out again) whenever the page bumps `scrollToTopRequest` — the nav
    /// menu's current page picked again, as a second tap on a tab does.
    func scrollsToTopOnRequest() -> some View {
        modifier(ScrollsToTopOnRequest())
    }
}

private struct ScrollsToTopOnRequest: ViewModifier {
    @Environment(\.scrollToTopRequest) private var request
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finder = ScrollViewFinder()

    func body(content: Content) -> some View {
        content
            .background { ScrollViewMarker(finder: finder).allowsHitTesting(false).accessibilityHidden(true) }
            .onChange(of: request) {
                finder.scrollToRest(animated: !reduceMotion)
            }
    }
}

/// The UIKit scroll view behind a SwiftUI `ScrollView` or `List`, and where
/// it rests with its large title out. SwiftUI's `scrollTo(edge: .top)` stops
/// at the collapsed bar's inset, leaving the page's large title folded away:
/// scrolling the scroll view itself back to its resting offset lets the bar
/// grow its title back, as a tap on the status bar does.
@MainActor
private final class ScrollViewFinder {
    weak var scrollView: UIScrollView?
    /// The offset it first showed at: the top, with the large title out.
    var restOffset: CGFloat?

    func scrollToRest(animated: Bool) {
        guard let scrollView else { return }
        let rest = restOffset ?? -scrollView.adjustedContentInset.top
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: rest), animated: animated)
    }
}

/// Sits behind the scroll view, the same size, and finds the UIKit scroll
/// view that shares its frame.
private struct ScrollViewMarker: UIViewRepresentable {
    let finder: ScrollViewFinder

    func makeUIView(context: Context) -> MarkerView {
        let view = MarkerView()
        view.finder = finder
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: MarkerView, context: Context) {
        view.finder = finder
    }

    final class MarkerView: UIView {
        var finder: ScrollViewFinder?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            find()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            find()
        }

        private func find() {
            guard let finder, finder.scrollView == nil, let window else { return }
            let frame = convert(bounds, to: window)
            var ancestor = superview
            while let level = ancestor {
                if let match = Self.scrollView(in: level, matching: frame, window: window) {
                    finder.scrollView = match
                    finder.restOffset = match.contentOffset.y
                    return
                }
                ancestor = level.superview
            }
        }

        /// The first scroll view under `view`, breadth first, laid out over
        /// `frame`: the page's own, before any scroll view nested in it.
        private static func scrollView(in view: UIView, matching frame: CGRect, window: UIWindow) -> UIScrollView? {
            var queue = [view]
            while !queue.isEmpty {
                let next = queue.removeFirst()
                if let scroll = next as? UIScrollView {
                    // Its frame runs under the bars, so it covers the
                    // marker rather than matching it exactly.
                    let other = scroll.convert(scroll.bounds, to: window)
                    if abs(other.minX - frame.minX) < 1, abs(other.width - frame.width) < 1,
                       other.minY <= frame.minY + 1, other.maxY >= frame.maxY - 1 {
                        return scroll
                    }
                }
                queue.append(contentsOf: next.subviews)
            }
            return nil
        }
    }
}
/// The Sessions S alone, without its gradient field, in the foreground
/// style: the app's mark where it should sit back (the business nav menu's
/// "Sessions Go" row, under the business's own rows).
struct SubduedSessionsMark: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            ForEach(SessionsMarkArt.lanes.indices, id: \.self) { index in
                SubduedMarkLane(points: SessionsMarkArt.lanes[index])
                    .opacity(SessionsMarkArt.laneOpacity[index])
            }
        }
        .scaleEffect(1.15)
        .frame(width: size, height: size)
    }
}

private struct SubduedMarkLane: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}
#endif

#if canImport(UIKit)
/// The brand's businesses' avatars for the business nav menu's nested menu,
/// as small rounded `UIImage`s: a native `Menu` row draws its image from an
/// `Image`, never a view that loads one, so they're fetched as the card
/// opens and kept for the next time.
@MainActor @Observable
final class BusinessNavPlaceIcons {
    /// A menu row's image, in points: about a list row's icon.
    static let side: CGFloat = 26

    private(set) var images: [URL: UIImage] = [:]
    /// How many avatars this card has; a view reading it redraws as each
    /// one arrives.
    var loaded: Int { images.count }

    /// `url`'s avatar: this card's, else one an earlier card kept.
    func image(for url: URL) -> UIImage? {
        let url = url.resolvingAsset(against: origin)
        return images[url] ?? Self.cache.object(forKey: url as NSURL)
    }

    nonisolated(unsafe) private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 64
        return cache
    }()

    /// Where host-relative paths load from, as the last load was given it.
    private var origin: URL?

    func load(_ urls: [URL], origin: URL?, scale: CGFloat) async {
        self.origin = origin
        for url in urls.map({ $0.resolvingAsset(against: origin) }) where images[url] == nil {
            if let kept = Self.cache.object(forKey: url as NSURL) {
                images[url] = kept
                continue
            }
            guard let decoded = await RemoteImageLoader.load(url, pixelSize: Self.side * scale, scale: scale),
                  !Task.isCancelled
            else { continue }
            let icon = Self.rounded(decoded, scale: scale)
            Self.cache.setObject(icon, forKey: url as NSURL)
            images[url] = icon
        }
    }

    /// `image` filling a `side`-point square with an avatar's rounded
    /// corners, so every row's mark is the same size and shape.
    static func rounded(_ image: UIImage, scale: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(scale, 1)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: side * 0.22).addClip()
            let factor = max(side / max(image.size.width, 1), side / max(image.size.height, 1))
            let drawn = CGSize(width: image.size.width * factor, height: image.size.height * factor)
            image.draw(in: CGRect(
                x: (side - drawn.width) / 2,
                y: (side - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height
            ))
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// A brand's businesses when there are too many for the nested menu
/// (``BusinessNavPlaces/usesSheet``): "TREMBLE locations", a search field,
/// "View all", then each business under its region, with its avatar, "Near
/// you" and the current one checked. Choosing one switches to it.
struct BusinessNavPlacesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let all: BusinessNavPlaces.Place
    /// The business's own avatar, which leads "View all".
    let allIconURL: URL?
    let places: BusinessNavPlaces
    let icons: BusinessNavPlaceIcons
    let onChoose: @MainActor (BusinessNavPlaces.Place) -> Void
    @State private var query = ""

    var body: some View {
        let matches = places.places(matching: query)
        NavigationStack {
            List {
                if query.isEmpty {
                    Section {
                        row(all, title: L10n.string("businessNav.viewAll"), line: all.detail) {
                            if let icon = allIconURL.flatMap({ icons.image(for: $0) }) {
                                Image(uiImage: icon)
                            } else {
                                Image(systemName: "square.grid.2x2")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                ForEach(Array(BusinessNavPlaces.sections(matches).enumerated()), id: \.offset) { _, section in
                    Section {
                        ForEach(section.places) { place in
                            row(place, title: place.name, line: BusinessNavMenu.placeLine(place)) {
                                avatar(place)
                            }
                        }
                    } header: {
                        if let title = section.title { Text(title) }
                    }
                }
            }
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, prompt: Text(L10n.string("businessNav.placesSearch")))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                        .tint(.primary)
                }
            }
        }
        .presentationBackground(Color.sessionsSecondaryBackground)
    }

    private var title: String {
        if let name = places.organizationName {
            return L10n.format("businessNav.placesTitle %@", name)
        }
        return all.name
    }

    private func row(
        _ place: BusinessNavPlaces.Place,
        title: String,
        line: String?,
        @ViewBuilder mark: () -> some View
    ) -> some View {
        Button {
            onChoose(place)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                mark()
                    .frame(width: BusinessNavPlaceIcons.side + 6, height: BusinessNavPlaceIcons.side + 6)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(place.isCurrent ? Color.accentColor : .primary)
                    if let line {
                        Text(line)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if place.isCurrent {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(place.isCurrent ? .isSelected : [])
    }

    @ViewBuilder
    private func avatar(_ place: BusinessNavPlaces.Place) -> some View {
        if let icon = place.iconURL.flatMap({ icons.image(for: $0) }) {
            Image(uiImage: icon)
        } else {
            Image(systemName: "mappin.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }
}
#endif
