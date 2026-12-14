#if canImport(UIKit)
import SwiftUI
import SessionsAccount
import SessionsDesignSystem
import SessionsGraphQL
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

/// What a business's home draws once its page has loaded: the operator's
/// blocks and the live records they read, and the footer's links.
public struct BusinessHomeContent: Hashable, Sendable {
    public let blocks: [HomePageBlock]
    public let staff: [HomeStaffMember]
    public let activities: [HomeActivity]
    public let context: HomeContext
    public let policies: [BusinessPolicyBlock]
    public let calendarURL: URL?
    public let googleCalendarURL: URL?

    public init(
        blocks: [HomePageBlock],
        staff: [HomeStaffMember],
        activities: [HomeActivity],
        context: HomeContext,
        policies: [BusinessPolicyBlock],
        calendarURL: URL?,
        googleCalendarURL: URL?
    ) {
        self.blocks = blocks
        self.staff = staff
        self.activities = activities
        self.context = context
        self.policies = policies
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
    }
}

/// The business a home is for: who it is, as its header and account card
/// name it.
public struct BusinessHomeIdentity: Hashable, Sendable {
    public let id: ID
    public let handle: String
    public let name: String
    public let iconURL: URL?
    /// Whether it sells gift cards, so the footer offers to redeem one.
    public let hasGiftCards: Bool

    public init(id: ID, handle: String, name: String, iconURL: URL?, hasGiftCards: Bool) {
        self.id = id
        self.handle = handle
        self.name = name
        self.iconURL = iconURL
        self.hasGiftCards = hasGiftCards
    }
}

/// Where a business's home is in loading.
public enum BusinessHomeStatus: Hashable, Sendable {
    case loading
    case loaded(BusinessHomeContent)
    case failed
}

/// What the app around a business's home adds to it: where its other pages
/// are, and the chrome only that app has. The page itself is
/// ``BusinessHomePage``, the same in Sessions Go and in the white label.
/// Links only: each app loads the page's data with its own model and hands
/// it over (Android's shared page loads its own, so its host also carries
/// Go's chrome flags).
public struct BusinessHomeHost {
    /// The operator's blocks' links: the schedule, a person, a product, a
    /// call to action.
    public var blockActions: HomeBlockActions
    /// The account card's links.
    public var accountActions: HomeAccountCardActions
    /// A session from Up next, with the whole loaded list and the zoom its
    /// page grows from.
    public var onOpenSession: @MainActor (ScheduleSession, [ScheduleSession], SessionZoomScope) -> Void
    /// The whole schedule, from Up next's header.
    public var onOpenSchedule: @MainActor () -> Void
    /// A location picked in the place switcher (nil is every location).
    public var onSelectLocation: @MainActor (ID?) -> Void
    /// The brand's other businesses, from the place switcher. Nil in an app
    /// that is one business's own.
    public var onOpenBusiness: (@MainActor (_ handle: String, _ name: String) -> Void)?
    /// The brand's own page, from the place switcher.
    public var onOpenOrganization: (@MainActor (_ handle: String, _ name: String) -> Void)?
    /// Whether the bar has a back button (Go, pushed from Discover); a tab's
    /// root has none.
    public var hasBackButton: Bool
    /// Pull to refresh, and the failed page's Try again.
    public var reload: @MainActor () async -> Void

    public init(
        blockActions: HomeBlockActions,
        accountActions: HomeAccountCardActions,
        onOpenSession: @escaping @MainActor (ScheduleSession, [ScheduleSession], SessionZoomScope) -> Void,
        onOpenSchedule: @escaping @MainActor () -> Void,
        onSelectLocation: @escaping @MainActor (ID?) -> Void,
        onOpenBusiness: (@MainActor (_ handle: String, _ name: String) -> Void)? = nil,
        onOpenOrganization: (@MainActor (_ handle: String, _ name: String) -> Void)? = nil,
        hasBackButton: Bool,
        reload: @escaping @MainActor () async -> Void
    ) {
        self.blockActions = blockActions
        self.accountActions = accountActions
        self.onOpenSession = onOpenSession
        self.onOpenSchedule = onOpenSchedule
        self.onSelectLocation = onSelectLocation
        self.onOpenBusiness = onOpenBusiness
        self.onOpenOrganization = onOpenOrganization
        self.hasBackButton = hasBackButton
        self.reload = reload
    }
}

/// A business's home — the native counterpart to its public web page, and
/// Android's `BusinessHomePage`: the operator's home-page blocks in their
/// order, opening on the profile header (the cover, the business's mark over
/// its foot, the name that opens the business's nav, the place switcher),
/// with the signed-in viewer's card under the calls to action, the schedule
/// slot's bookable times, leagues and Up next where the operator put the
/// schedule, and the footer's links and policies at the foot. Blueprint's
/// Home tab and Go's business page both draw it; the host says where the
/// rest of the business is, and adds its own chrome (Go's favourite heart
/// beside the cover's mark, its link to the brand's page in the footer).
///
/// The host themes it (the business's brand) and attaches its navigation
/// destinations around it.
public struct BusinessHomePage<Corner: View, FooterExtras: View>: View {
    private let status: BusinessHomeStatus
    private let identity: BusinessHomeIdentity?
    /// The header as the skeleton draws it while the page first loads.
    private let loadingPreview: BusinessPagePreview?
    private let locations: PublicLocationPages
    private let selectedLocation: ID?
    private let placeSwitcher: PublicPlaceSwitcherData?
    private let account: HomeAccountModel?
    private let reviews: ReviewEntryModel?
    private let showtimes: ShowtimesSectionModel?
    private let client: GraphQLClient
    private let assetBaseURL: URL
    private let host: BusinessHomeHost
    private let corner: ((HeroCornerPlacement) -> Corner)?
    private let footerExtras: () -> FooterExtras

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(VerticalsHost.self) private var verticals
    /// The status bar and the navigation bar's height: the page's top safe
    /// area, read here because the scroll content ignores it so the cover can
    /// run up under the bars.
    @State private var barInset: CGFloat = 0
    /// Whether the cover's mark and name have scrolled under the bar, which
    /// then carries them.
    @State private var identityUnderBar = false
    /// The page's scroll, so the bar's brand pill can take it back to the cover.
    @State private var scrollPosition = ScrollPosition(edge: .top)
    /// The schedule slot's and the account card's rows grow into the
    /// session's page.
    @Namespace private var zoom
    @State private var redeemingGiftCard = false

    public init(
        status: BusinessHomeStatus,
        identity: BusinessHomeIdentity?,
        loadingPreview: BusinessPagePreview?,
        locations: PublicLocationPages,
        selectedLocation: ID?,
        placeSwitcher: PublicPlaceSwitcherData?,
        account: HomeAccountModel?,
        reviews: ReviewEntryModel?,
        showtimes: ShowtimesSectionModel? = nil,
        client: GraphQLClient,
        assetBaseURL: URL,
        host: BusinessHomeHost,
        corner: ((HeroCornerPlacement) -> Corner)?,
        @ViewBuilder footerExtras: @escaping () -> FooterExtras
    ) {
        self.status = status
        self.identity = identity
        self.loadingPreview = loadingPreview
        self.locations = locations
        self.selectedLocation = selectedLocation
        self.placeSwitcher = placeSwitcher
        self.account = account
        self.reviews = reviews
        self.showtimes = showtimes
        self.client = client
        self.assetBaseURL = assetBaseURL
        self.host = host
        self.corner = corner
        self.footerExtras = footerExtras
    }

    public var body: some View {
        Group {
            switch status {
            case .loaded(let content):
                page(content)
            case .failed:
                ScrollView {
                    SessionsErrorState { Task { await host.reload() } }
                        .padding(.top, SessionsSpacing.xxl)
                }
                // No header to sit under: the bar is solid and names the page.
                .businessHomeBarBackdrop(covered: false)
                .background(brand.surfaceSecondaryBackground)
            case .loading:
                ScrollView {
                    HomePageSkeleton(preview: loadingPreview, barInset: barInset, assetBaseURL: assetBaseURL)
                }
                .scrollDisabled(true)
                .ignoresSafeArea(.container, edges: .top)
                // Clear over the skeleton's cover, as over the page's.
                .businessHomeBarBackdrop(covered: true)
                .background(brand.surfaceSecondaryBackground)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barInset = $0 }
        // The bar carries the business's mark and name over the cover, never
        // a bare title; the inline title only names the back button.
        .navigationTitle(identity?.name ?? loadingPreview?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        // The profile header names the page at the top; the bar's pill takes
        // over once that has scrolled under it — and on a failed page, with no
        // header to name it. It opens the business's nav, where Home again
        // goes back up to the header. Home has no other bar actions.
        .businessNavTitle(.home, shown: showsBarTitle, hasBackButton: host.hasBackButton, barActions: 0) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .sheet(isPresented: $redeemingGiftCard) {
            if let identity {
                RedeemGiftCardSheet(
                    model: RedeemGiftCardModel(client: client, businessId: identity.id),
                    // The card's balance, and anything on the page it changes.
                    onRedeemed: {
                        await host.reload()
                        await account?.load()
                    }
                )
                .brandTheme(brand)
            }
        }
    }

    private var showsBarTitle: Bool {
        if case .failed = status { return true }
        return identityUnderBar
    }

    private func page(_ content: BusinessHomeContent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                blocks(content)
                footer(content)
                    .padding(.top, SessionsSpacing.xxl)
            }
            .padding(.bottom, SessionsSpacing.xl)
        }
        .scrollPosition($scrollPosition)
        // The cover runs edge to edge, up under the status bar and the glass
        // bar floating over it.
        .ignoresSafeArea(.container, edges: .top)
        .businessHomeBarBackdrop(covered: !identityUnderBar)
        .reviewEntry(reviews)
        .background(brand.surfaceSecondaryBackground)
        // A scoped block leaving with the place folds rather than popping.
        .sessionsAnimation(value: selectedLocation)
        .refreshable { await host.reload() }
    }

    private func blocks(_ content: BusinessHomeContent) -> some View {
        var view = HomeBlocksView(
            blocks: content.blocks,
            staff: content.staff,
            activities: content.activities,
            context: content.context,
            actions: host.blockActions,
            locationScope: locations.scope(selectedLocation)
        ) {
            HomeScheduleSlot(
                handle: identity?.handle ?? content.context.businessHandle ?? "",
                locations: locations,
                selectedLocation: selectedLocation,
                onOpenSession: { row, ordered in
                    host.onOpenSession(row, ordered, SessionZoomScope(namespace: zoom, name: "upNext"))
                },
                onOpenSchedule: host.onOpenSchedule
            )
            .sessionZoomScope(zoom, name: "upNext")
        } heroAccessory: {
            accountCard(content)
        } showtimesContent: { block in
            Group {
                if let showtimes {
                    ShowtimesSection(model: showtimes, blockId: block.id)
                } else {
                    ShowtimesSection(handle: identity?.handle ?? content.context.businessHandle ?? "", blockId: block.id)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
        // The business's mark and name, large on the cover.
        .heroIdentity(iconURL: identity?.iconURL, barInset: barInset, collapsed: $identityUnderBar)
        // The page's place switcher is the hero's secondary line, as on the
        // web: the business's locations, and in Go the brand's other
        // businesses too.
        .heroPlaceSwitcher(placeSwitcher) { switcher, darkText in
            PublicPlaceSwitcher(
                switcher,
                style: .hero(dark: darkText),
                onSelect: host.onSelectLocation,
                onOpenBusiness: host.onOpenBusiness,
                onOpenOrganization: host.onOpenOrganization
            )
        }
        if let corner {
            // Go's favourite heart, beside the profile header's mark as on
            // the web; on a cover without one, its top-trailing corner,
            // below the bars the cover runs up under.
            view = view.heroCorner { placement in
                corner(placement).padding(.top, placement.isCover ? barInset : 0)
            }
        }
        return view
            // A featured night the viewer holds offers their tickets.
            .environment(\.heldSessionIDs, verticals.isSignedIn ? account?.heldSessionIDs ?? [] : [])
            // The products block's small cards wear this business's mark.
            .environment(\.productCardIssuer, identity.map { ProductCardIssuer(name: $0.name, iconURL: $0.iconURL) })
    }

    @ViewBuilder
    private func accountCard(_ content: BusinessHomeContent) -> some View {
        if let account, let identity {
            HomeAccountCard(
                model: account,
                businessName: identity.name,
                businessIconURL: identity.iconURL,
                assetBaseURL: assetBaseURL,
                timeZone: content.context.timeZone,
                currencyCode: content.context.currencyCode,
                actions: host.accountActions
            )
            .sessionZoomScope(zoom, name: "accountCard")
            // Under the profile header's calls to action, in the page's gutter.
            .homeAccountCardSeat()
            .transition(.sessionsCollapse)
        }
    }

    /// The foot of the page: Redeem a gift card over the footer, then the
    /// policies and links, the host's own rows (Go's brand page) and the
    /// socials, in the web footer's order.
    private func footer(_ content: BusinessHomeContent) -> some View {
        BusinessHomeFooter(
            handle: identity?.handle ?? content.context.businessHandle ?? "",
            socialLinks: content.context.socialLinks,
            policies: content.policies,
            calendarURL: content.calendarURL,
            googleCalendarURL: content.googleCalendarURL
        ) {
            // A business that sells no gift cards has none to redeem.
            if verticals.isSignedIn, identity?.hasGiftCards == true {
                Button {
                    redeemingGiftCard = true
                } label: {
                    Label(L10n.string("giftcard.redeem.title"), systemImage: "giftcard")
                }
                .buttonStyle(.sessions(.secondary))
            }
        } brand: {
            footerExtras()
        }
    }
}

public extension BusinessHomePage where Corner == EmptyView {
    /// A home with nothing on its cover's corner (the white label's).
    init(
        status: BusinessHomeStatus,
        identity: BusinessHomeIdentity?,
        loadingPreview: BusinessPagePreview?,
        locations: PublicLocationPages,
        selectedLocation: ID?,
        placeSwitcher: PublicPlaceSwitcherData?,
        account: HomeAccountModel?,
        reviews: ReviewEntryModel?,
        showtimes: ShowtimesSectionModel? = nil,
        client: GraphQLClient,
        assetBaseURL: URL,
        host: BusinessHomeHost,
        @ViewBuilder footerExtras: @escaping () -> FooterExtras
    ) {
        self.init(
            status: status,
            identity: identity,
            loadingPreview: loadingPreview,
            locations: locations,
            selectedLocation: selectedLocation,
            placeSwitcher: placeSwitcher,
            account: account,
            reviews: reviews,
            showtimes: showtimes,
            client: client,
            assetBaseURL: assetBaseURL,
            host: host,
            corner: nil,
            footerExtras: footerExtras
        )
    }
}
#endif
