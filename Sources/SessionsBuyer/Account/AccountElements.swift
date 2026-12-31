#if canImport(UIKit)
import SwiftUI
import SessionsAccount
import SessionsDesignSystem
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

// The account hub's parts on their own — "You at <business>", the upcoming
// bookings and the passes — as Sessions Kit's `SessionsMemberCard`,
// `SessionsReservationsView` and `SessionsPassesView` draw them (the web's
// `<sessions-account-card>`, `<sessions-reservations>` and
// `<sessions-active-products>`). Each opens what it leads to over itself, in
// a sheet with a stack of its own.

/// The screen an account route opens.
public struct AccountRouteDestination: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    let route: AccountRoute
    var challenges: [ChallengesModel.ChallengeItem] = []
    var onChanged: @MainActor () async -> Void = {}
    /// Account settings opened from the account card's passkey offer: it
    /// starts adding one as it opens.
    var startsPasskey = false

    public init(route: AccountRoute) {
        self.route = route
    }

    init(
        route: AccountRoute,
        challenges: [ChallengesModel.ChallengeItem],
        startsPasskey: Bool = false,
        onChanged: @escaping @MainActor () async -> Void
    ) {
        self.route = route
        self.challenges = challenges
        self.startsPasskey = startsPasskey
        self.onChanged = onChanged
    }

    public var body: some View {
        switch route {
        case .schedule:
            AccountScheduleScreen()
        case .purchases:
            // Go's purchases list, this business's alone: the rows carry no
            // business name, and a tap opens the same purchase page.
            PurchasesScreen(businessHandle: session.handle)
        case .purchase(let row):
            PurchaseDetailView(purchase: row) { await onChanged() }
        case .challenges:
            ChallengeListEmbed(challenges: challenges)
        case .challenge(let item):
            ChallengeDetailView(challengeId: item.id, name: item.name)
        case .challengeID(let id):
            ChallengeDetailView(challengeId: id, name: nil)
        case .settings:
            AccountSettingsView(
                client: session.client,
                publishableKey: chrome.chrome?.platformStripePublishableKey,
                merchantName: chrome.chrome?.name ?? "Sessions",
                onSignOut: { await session.signOut() },
                startsPasskey: startsPasskey,
                onAccountDeleted: { await session.signOut() }
            )
        case .reviews:
            MyReviewsView(businessHandle: session.handle)
        case .alerts:
            MyAlertsView(businessHandle: session.handle)
        }
    }
}

extension View {
    /// Presents `route` over this view in a sheet with a stack of its own,
    /// in the business's brand, closing with the X.
    func accountRouteSheet(
        _ route: Binding<AccountRoute?>,
        challenges: [ChallengesModel.ChallengeItem] = [],
        onChanged: @escaping @MainActor () async -> Void = {}
    ) -> some View {
        modifier(AccountRouteSheet(route: route, challenges: challenges, onChanged: onChanged))
    }
}

private struct AccountRouteSheet: ViewModifier {
    @Environment(\.brandTheme) private var brand
    @Binding var route: AccountRoute?
    let challenges: [ChallengesModel.ChallengeItem]
    let onChanged: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content.sheet(item: $route) { route in
            NavigationStack {
                AccountRouteDestination(route: route, challenges: challenges, onChanged: onChanged)
                    .navigationDestination(for: AccountRoute.self) {
                        AccountRouteDestination(route: $0, challenges: challenges, onChanged: onChanged)
                    }
                    .navigationDestination(for: BuyerRoute.self) { route in
                        if case .session(let id, let handle, let title, let preview) = route {
                            SessionDetailView(sessionId: id, handle: handle, title: title, preview: preview.value)
                        }
                    }
                    .verticalsDestinations()
                    .toolbar { SessionsCloseToolbarItem { self.route = nil } }
            }
            .brandTheme(brand)
            .tint(brand.accentTextColor)
            .presentationBackground(brand.surfaceSecondaryBackground)
        }
    }
}

/// Signed out, in an element's place: what signing in shows here, and the
/// button that does it.
struct AccountElementSignIn: View {
    @Environment(BuyerHost.self) private var session
    let title: String

    var body: some View {
        VStack(spacing: SessionsSpacing.md) {
            SessionsEmptyState(title, systemImage: "person.crop.circle", compact: true)
            Button(L10n.string("elements.signIn.action")) {
                session.requestSignIn(.mySessions)
            }
            .buttonStyle(.sessions(.primary))
        }
        .frame(maxWidth: .infinity)
        .sessionsCardSurface(padding: SessionsSpacing.lg)
    }
}

// MARK: - You at <business>

/// "You at <business>": the signed-in viewer's next place, the pass they'd
/// use next and their challenge — the account card the business's home page
/// leads with. Draws nothing signed out.
public struct BuyerMemberCard: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(VerticalsHost.self) private var verticals
    @Environment(CarouselPresenter.self) private var carousel
    @Environment(\.openURL) private var openURL
    @State private var model: HomeAccountModel?
    @State private var route: AccountRoute?

    public init() {}

    public var body: some View {
        Group {
            if session.isSignedIn, let business = chrome.chrome {
                if let model {
                    HomeAccountCard(
                        model: model,
                        businessName: business.name,
                        businessIconURL: business.iconURL,
                        assetBaseURL: session.origin,
                        // The device's zone, as every session time reads (#4086).
                        timeZone: .autoupdatingCurrent,
                        currencyCode: verticals.currencyCode,
                        actions: actions
                    )
                } else {
                    HomeAccountCardPlaceholder(businessName: business.name)
                }
            }
        }
        .task(id: "\(chrome.chrome?.id.rawValue ?? "")-\(session.currentUser?.id.rawValue ?? "")") {
            guard session.isSignedIn, let business = chrome.chrome else {
                model = nil
                return
            }
            let card = HomeAccountModel(client: session.client, businessId: business.id)
            model = card
            await card.load()
        }
        .accountRouteSheet($route) { await model?.load() }
    }

    private var actions: HomeAccountCardActions {
        HomeAccountCardActions(
            onOpenSession: { id, title in
                carousel.present(items: [SessionRef(id: id, handle: session.handle, title: title, startAt: .now, endAt: nil)], selection: id)
            },
            onOpenSchedule: { openOnSessions(nil) },
            onOpenAccount: nil,
            onOpenPurchases: { route = .purchases },
            onOpenProducts: { openOnSessions("products") },
            onOpenChallenge: { route = .challengeID($0) },
            onOpenBookings: { route = .schedule },
            onOpenHolding: { _ in route = .purchases },
            onOpenSettings: { route = .settings },
            onSignOut: { Task { await session.signOut() } }
        )
    }

    /// The business's own page on Sessions, as the web card links without a
    /// `schedule-url` or `products-url`.
    private func openOnSessions(_ page: String?) {
        var url = session.origin.appending(path: "@\(session.handle)")
        if let page { url.append(path: page) }
        openURL(url)
    }
}

// MARK: - Upcoming bookings

/// The viewer's upcoming bookings with the business, as the schedule lists
/// them; each opens its session. Signed out, a way to sign in.
public struct BuyerReservationsView: View {
    @Environment(BuyerHost.self) private var session
    @State private var schedule: AccountScheduleModel?

    public init() {}

    public var body: some View {
        Group {
            if session.isSignedIn {
                if let schedule {
                    MyScheduleContent(schedule: schedule, mode: .list, fixedWindow: true)
                } else {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        ForEach(0..<3, id: \.self) { _ in BookingRowCardSkeleton() }
                    }
                }
            } else if !session.phase.isLaunching {
                AccountElementSignIn(title: L10n.string("elements.signIn.reservations"))
            }
        }
        .task(id: "\(session.handle)-\(session.currentUser?.id.rawValue ?? "")") {
            guard session.isSignedIn else {
                schedule = nil
                return
            }
            let model = AccountScheduleModel(client: session.client, handle: session.handle)
            schedule = model
            await model.reload()
        }
    }
}

// MARK: - Passes

/// The viewer's passes, memberships and gift cards from the business; each
/// opens its details. Signed out, a way to sign in.
public struct BuyerPassesView: View {
    @Environment(BuyerHost.self) private var session
    @State private var model: AccountModel?
    @State private var route: AccountRoute?

    public init() {}

    public var body: some View {
        Group {
            if session.isSignedIn {
                if let model {
                    LoadingView(model.status, retry: { Task { await model.load() } }) { payload in
                        BuyerPassesList(purchases: payload.purchases) { route = .purchase($0) }
                    } empty: {
                        EmptyView()
                    } skeleton: {
                        skeleton
                    }
                } else {
                    skeleton
                }
            } else if !session.phase.isLaunching {
                AccountElementSignIn(title: L10n.string("elements.signIn.passes"))
            }
        }
        .task(id: "\(session.handle)-\(session.currentUser?.id.rawValue ?? "")") {
            guard session.isSignedIn else {
                model = nil
                return
            }
            let account = AccountModel(
                rootClient: session.client,
                businessHandle: session.handle,
                updatesBookingSurfaces: session.updatesBookingSurfaces
            )
            model = account
            await account.load()
        }
        .accountRouteSheet($route) { await model?.load() }
    }

    /// The list's own rows, fed placeholder data.
    private var skeleton: some View {
        BuyerPassesList(purchases: [.placeholder(1), .placeholder(2)], onOpen: { _ in })
            .skeleton()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.string("common.loading"))
    }
}

/// The passes section: its heading, then each pass's card; with none, where
/// they will land.
struct BuyerPassesList: View {
    let purchases: [OwnedProduct]
    let onOpen: @MainActor (OwnedProduct) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SectionHeader(L10n.string("account.products"))
            if purchases.isEmpty {
                SessionsEmptyState(
                    L10n.string("account.products.empty.title"),
                    message: L10n.string("account.products.empty.message"),
                    systemImage: "ticket",
                    compact: true
                )
            } else {
                ForEach(purchases) { purchase in
                    Button { onOpen(purchase) } label: {
                        PurchaseCard(row: purchase).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .purchasePeek(purchase) { onOpen(purchase) }
                }
            }
        }
    }
}

private extension OwnedProduct {
    /// A pass's shape, for the skeleton.
    static func placeholder(_ index: Int) -> OwnedProduct {
        OwnedProduct(
            id: ID("placeholder-\(index)"),
            kind: .pass,
            name: "Ten session pass",
            price: 10000,
            status: "active",
            sessionsRemaining: 6,
            totalSessions: 10,
            balanceRemaining: nil,
            expiresAt: nil,
            currentPeriodEnd: nil,
            giftCardCode: nil,
            cancellationAt: nil,
            billingIssue: nil,
            billingInterval: nil,
            card: nil
        )
    }
}
#endif
