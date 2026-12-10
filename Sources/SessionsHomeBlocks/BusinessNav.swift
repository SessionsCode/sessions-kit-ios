import SwiftUI
import SessionsDesignSystem

/// A page of a business's own nav — the web's business header nav (Home,
/// Schedule, Account; `useBusinessPublicNavItems`), plus the pages that sit
/// under one of them (the products page, under Home: the web has no
/// products tab, since the storefront is the home page's products block, so
/// here it is only ever a breadcrumb under Home).
public enum BusinessNavPage: Hashable, Sendable {
    case home
    case schedule
    case account
    /// The passes and memberships page, under Home. The nav calls it
    /// "Shop" on every host, whatever the page itself is titled.
    case shop

    /// The pages the nav lists, in the web's order.
    public static let topLevel: [BusinessNavPage] = [.home, .schedule, .account]

    /// The top-level page this one sits under, for a page that isn't one.
    public var parent: BusinessNavPage? {
        switch self {
        case .shop: .home
        case .home, .schedule, .account: nil
        }
    }

    /// The page's name in the business's nav (the menu's rows).
    public var title: String {
        switch self {
        case .home: L10n.string("businessNav.home")
        case .schedule: L10n.string("businessNav.schedule")
        case .account: L10n.string("businessNav.account")
        case .shop: L10n.string("businessNav.shop")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .schedule: "calendar"
        case .account: "person.crop.circle"
        case .shop: "bag"
        }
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
    /// The business's brand. The pill and its menu wear it themselves, so
    /// they're in the business's colours even where the bar sits outside
    /// the host's branded content (Go's business page brands its content,
    /// not the bar).
    public let brand: BrandTheme?
    /// The host moves to `page`: switches tab, pops back or pushes it.
    public let open: @MainActor (BusinessNavPage) -> Void

    public init(
        name: String,
        iconURL: URL?,
        iconThumbHash: String? = nil,
        brand: BrandTheme? = nil,
        open: @escaping @MainActor (BusinessNavPage) -> Void
    ) {
        self.name = name
        self.iconURL = iconURL
        self.iconThumbHash = iconThumbHash
        self.brand = brand
        self.open = open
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
    func businessNavTitle(
        _ current: BusinessNavPage,
        pageTitle: String? = nil,
        shown: Bool = true,
        hasBackButton: Bool = true,
        barActions: Int = 1,
        namesPageInPill: Bool = false,
        onReselect: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(BusinessNavTitle(
            current: current,
            pageTitle: pageTitle,
            shown: shown,
            hasBackButton: hasBackButton,
            barActions: barActions,
            namesPageInPill: namesPageInPill,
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

    /// The widest the pill may be on a bar `width` wide.
    static func pillCap(width: CGFloat, hasBackButton: Bool, barActions: Int) -> CGFloat {
        var reserved = 2 * margin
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
    let onReselect: (@MainActor () -> Void)?
    @State private var menuOpen = false
    /// The page has scrolled its large title away.
    @State private var scrolled = false
    @State private var pageWidth: CGFloat = 0

    private var cap: CGFloat? {
        guard pageWidth > 0 else { return nil }
        return BusinessNavBar.pillCap(width: pageWidth, hasBackButton: hasBackButton, barActions: barActions)
    }

    private var subtitle: String? {
        current == .home || !(scrolled || namesPageInPill) ? nil : pageTitle ?? current.title
    }

    func body(content: Content) -> some View {
        if let nav {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    // The large title has scrolled off: it sits in the top
                    // `largeTitleHeight` of the content, under the bar.
                    geometry.contentOffset.y + geometry.contentInsets.top > BusinessNavBar.largeTitleHeight
                } action: { _, isScrolled in
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86)) {
                        scrolled = isScrolled
                    }
                }
                .modifier(PageTitleInPill(enabled: current != .home, large: !namesPageInPill))
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        BusinessBrandTitle(
                            name: nav.name,
                            iconURL: nav.iconURL,
                            iconThumbHash: nav.iconThumbHash,
                            maxWidth: cap,
                            opensMenu: true,
                            subtitle: subtitle
                        ) {
                            menuOpen = true
                        }
                        .navBrand(nav.brand)
                        .businessBarTitleReveal(shown)
                        .businessNavMenu(nav, current: current, isPresented: $menuOpen, onReselect: onReselect)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        } else {
            content
        }
    }
}

public extension View {
    /// Opens the business's nav menu (``BusinessNav``) from this view while
    /// `isPresented`: a popover of the business's pages with `current`
    /// marked. Picking another page opens it; picking `current` again calls
    /// `onReselect`.
    func businessNavMenu(
        _ nav: BusinessNav,
        current: BusinessNavPage,
        isPresented: Binding<Bool>,
        onReselect: (@MainActor () -> Void)? = nil
    ) -> some View {
        modifier(BusinessNavMenuPresenter(nav: nav, current: current, isPresented: isPresented, onReselect: onReselect))
    }
}

private struct BusinessNavMenuPresenter: ViewModifier {
    @Environment(\.brandTheme) private var brand
    let nav: BusinessNav
    let current: BusinessNavPage
    @Binding var isPresented: Bool
    let onReselect: (@MainActor () -> Void)?

    private var surface: Color { (nav.brand ?? brand).surfacePrimaryBackground }

    func body(content: Content) -> some View {
        content.popover(isPresented: $isPresented, arrowEdge: .top) {
            BusinessNavMenu(nav: nav, current: current) { page in
                isPresented = false
                if page == current {
                    onReselect?()
                } else {
                    nav.open(page)
                }
            }
            .navBrand(nav.brand)
            .presentationCompactAdaptation(.popover)
            // Near-solid: the menu reads as a surface of its own, not the
            // page showing through glass.
            .presentationBackground {
                ZStack {
                    Rectangle().fill(.thickMaterial)
                    surface.opacity(0.85)
                }
            }
        }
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
    @Environment(\.brandTheme) private var brand
    let nav: BusinessNav
    let current: BusinessNavPage
    let onSelect: @MainActor (BusinessNavPage) -> Void

    private var rows: [(page: BusinessNavPage, depth: Int)] {
        BusinessNavPage.topLevel.flatMap { page -> [(page: BusinessNavPage, depth: Int)] in
            var rows = [(page: page, depth: 0)]
            if current.parent == page { rows.append((page: current, depth: 1)) }
            return rows
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: SessionsSpacing.sm + 2) {
                Avatar(
                    name: nav.name,
                    url: nav.iconURL,
                    thumbHash: nav.iconThumbHash,
                    size: 36,
                    rounded: true,
                    brandFill: true
                )
                .accessibilityHidden(true)
                Text(nav.name)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.top, SessionsSpacing.lg)
            .padding(.bottom, SessionsSpacing.md)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Divider()
                .padding(.horizontal, SessionsSpacing.lg)

            VStack(spacing: 2) {
                ForEach(rows, id: \.page) { row in
                    rowButton(row.page, depth: row.depth)
                }
            }
            .padding(SessionsSpacing.sm)
        }
        // Grows with Dynamic Type rather than clipping its rows.
        .frame(minWidth: 260, idealWidth: 280)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func rowButton(_ page: BusinessNavPage, depth: Int) -> some View {
        let isCurrent = page == current
        // The parent of the page you're on: part of where you are, not it.
        let onTrail = current.parent == page
        let shape = RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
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
                Image(systemName: page.systemImage)
                    .symbolVariant(isCurrent ? .fill : .none)
                    .font(.body.weight(.medium))
                    .frame(minWidth: 24)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(isCurrent || onTrail ? SessionsTypography.rowTitleStrong : SessionsTypography.rowTitle)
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
