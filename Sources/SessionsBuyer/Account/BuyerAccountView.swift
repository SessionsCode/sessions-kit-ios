#if canImport(UIKit)
import SwiftUI
import SessionsAccount
import SessionsDesignSystem
import SessionsHomeBlocks
import SessionsVerticals
import SessionsModels

/// Destinations reachable from the account hub.
public enum AccountRoute: Hashable, Identifiable {
    /// The viewer's own schedule here (Account › Schedule).
    case schedule
    case purchases
    case purchase(OwnedProduct)
    case challenges
    case challenge(ChallengesModel.ChallengeItem)
    /// A challenge known only by its id (the account card's).
    case challengeID(ID)

    public var id: Self { self }
    case settings
    case reviews
    case alerts
}

/// The viewer's account with the business: "You at <business>", their teams,
/// balances, passes, challenges and settings — signed out, the business's own
/// sign-in page. The white label's Account tab and Sessions Kit's account.
public struct BuyerAccountView: View {
    @Environment(BuyerHost.self) private var session
    @Environment(BusinessChromeModel.self) private var chrome
    @Environment(BuyerRouter.self) private var router
    @Environment(\.brandTheme) private var brand
    @Environment(\.buyerPresentation) private var presentation
    /// The business's nav, when a host draws its pill over the page.
    @Environment(\.businessNav) private var businessNav
    @Environment(\.openURL) private var openURL
    @Environment(CarouselPresenter.self) private var carousel
    /// A screen opened over the account where it can't push one (Sessions Kit).
    @State private var presentedRoute: AccountRoute?
    @State private var model: AccountModel?
    @State private var path = NavigationPath()
    /// Redeem gift card, with the code it opens with: a gift card link's,
    /// else none.
    @State private var redeeming: RedeemGiftCardRequest?
    /// The gift card link's sheet has been opened, so it opens once.
    @State private var openedRedeemLink = false
    @State private var showingDeveloperSettings = false
    /// Bumped by pull to refresh so the balances due reload with the rest.
    @State private var refreshID = 0
    /// The business and sign-in the current model was made for.
    @State private var modelKey: String?
    /// "You at <business>" without the identity row: what's next, the pass
    /// in hand and the next milestone — Home's card, leading the account.
    @State private var summary: HomeAccountModel?
    @Environment(VerticalsHost.self) private var verticals
    /// The app's developer settings, behind a gear in the bar (debug builds).
    private let developerSettings: (() -> AnyView)?
    /// Lists the viewer's upcoming bookings here, as the web's
    /// `<sessions-account>` does; the white label keeps them on its Schedule
    /// tab's My sessions instead.
    private let showsUpcoming: Bool
    /// A gift card link's code (`/@handle/redeem/gift-card/<CODE>`, its QR
    /// code's): Redeem gift card opens over the account once it has
    /// loaded, the code filled in for the person to confirm. Sessions Kit's
    /// link sheet passes it, as Go's business account does.
    private let redeemGiftCardCode: String?
    @State private var upcoming: AccountScheduleModel?
    /// Lets the card offer a passkey while the person has none (a strip at
    /// its foot and "Add a passkey" in its menu), as the web's account card
    /// does. The white label sets it: it has no Sessions-wide account page
    /// to carry the offer. Sessions Kit, inside a business's own app, can't
    /// hold a passkey.
    private let offersPasskey: Bool
    /// Whether they have no passkey yet. False until their passkeys load, so
    /// the offer never flashes for someone who has one.
    @State private var needsPasskey = false
    /// Account settings opened from that offer: it starts the passkey sheet.
    @State private var startsPasskey = false

    public init(
        showsUpcoming: Bool = false,
        offersPasskey: Bool = false,
        redeemGiftCardCode: String? = nil,
        developerSettings: (() -> AnyView)? = nil
    ) {
        self.showsUpcoming = showsUpcoming
        self.offersPasskey = offersPasskey
        self.redeemGiftCardCode = redeemGiftCardCode
        self.developerSettings = developerSettings
    }

    public var body: some View {
        if presentation == .push {
            NavigationStack(path: $path) { page }
                .environment(\.pushBuyerRoute, PushBuyerRouteAction { path.append($0) })
        } else {
            page
                .accountRouteSheet($presentedRoute, challenges: loadedChallenges) { await model?.load() }
        }
    }

    /// Opens `route` the way this host can: pushed in the account's own
    /// stack, or over the account in a sheet of its own.
    private func open(_ route: AccountRoute) {
        if presentation == .push {
            path.append(route)
        } else {
            presentedRoute = route
        }
    }

    /// The account's pages, at the stack's root.
    private func show(_ route: AccountRoute) {
        if presentation == .push {
            path = NavigationPath([route])
        } else {
            presentedRoute = route
        }
    }

    @ViewBuilder
    private func sessionDestination(_ route: BuyerRoute) -> some View {
        if case .session(let id, let handle, let title, let preview) = route {
            SessionDetailView(sessionId: id, handle: handle, title: title, preview: preview.value)
        }
    }

    private var page: some View {
            Group {
                switch session.phase {
                case .launching:
                    AccountSkeleton(businessName: chrome.chrome?.name ?? "")
                case .anonymous:
                    signInPrompt
                case .signedIn:
                    if let model {
                        content(model)
                    } else {
                        loading
                    }
                }
            }
            .navigationTitle(L10n.string("account.title"))
            // The business's pill, opening its nav (where the host has one).
            .businessNavTitle(.account, hasBackButton: presentation != .push, barActions: developerSettings == nil ? 0 : 1)
            .toolbar {
                if developerSettings != nil {
                    // Trailing, under a business's pill, so the pill sits at
                    // the leading edge on every page.
                    if businessNav != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            SessionsSettingsButton { showingDeveloperSettings = true }
                        }
                    } else {
                        SessionsSettingsToolbarItem { showingDeveloperSettings = true }
                    }
                }
            }
            .sheet(isPresented: $showingDeveloperSettings) {
                developerSettings?()
            }
            .background(brand.surfaceSecondaryBackground)
            .navigationDestination(for: AccountRoute.self) { route in
                destination(route)
            }
            // My schedule's rows push their session. Without this the stack
            // had no destination for `Route`, and a tap on a booking did
            // nothing.
            .navigationDestination(for: BuyerRoute.self) { sessionDestination($0) }
            // A pass Home's card opened: its details, once purchases load.
            .onChange(of: pendingHoldingKey, initial: true) { _, _ in
                guard let id = router.pendingHoldingID, case .loaded = model?.status else { return }
                router.pendingHoldingID = nil
                openHolding(id)
            }
            // A gift card link: Redeem gift card, its code filled in, once
            // the account (and the business it redeems at) has loaded.
            .onChange(of: redeemLinkReady, initial: true) { _, ready in
                guard ready, !openedRedeemLink, let code = redeemGiftCardCode else { return }
                openedRedeemLink = true
                redeeming = RedeemGiftCardRequest(code: code)
            }
            // An account link the app was opened with: the screen it names,
            // over the account. Each is the person's own, so signed out the
            // sign-in comes first.
            .onChange(of: router.pendingAccountRoute, initial: true) { _, route in
                guard let route else { return }
                router.pendingAccountRoute = nil
                if session.isSignedIn {
                    show(route)
                } else {
                    session.requestSignIn(.mySessions) { show(route) }
                }
            }
            .verticalsDestinations()
            // Asked again on every return to the account, so adding one in
            // Account settings puts the offer away.
            .task(id: "\(phaseID)-\(path.isEmpty && presentedRoute == nil)") {
                await loadPasskeyStatus()
            }
            .task(id: "\(chrome.chrome?.id.rawValue ?? "")-\(phaseID)") {
                guard case .signedIn = session.phase, let business = chrome.chrome else {
                    summary = nil
                    return
                }
                let card = HomeAccountModel(client: session.client, businessId: business.id)
                summary = card
                await card.load()
            }
            .task(id: "\(session.handle)-\(phaseID)") {
                guard case .signedIn = session.phase else {
                    model = nil
                    upcoming = nil
                    return
                }
                if showsUpcoming, upcoming?.handle != session.handle {
                    let schedule = AccountScheduleModel(client: session.client, handle: session.handle)
                    upcoming = schedule
                    Task { await schedule.reload() }
                }
                // The task runs again each time a pushed screen pops back
                // here: keep the model (and what it shows) and refresh it in
                // place, rather than starting over from the skeleton.
                let key = "\(session.handle)-\(phaseID)"
                if let model, modelKey == key {
                    await model.load()
                    return
                }
                let model = AccountModel(
                    rootClient: session.client,
                    businessHandle: session.handle,
                    updatesBookingSurfaces: session.updatesBookingSurfaces
                )
                self.model = model
                modelKey = key
                await model.load()
            }
    }

    /// Who the account is for — not their details, so a refreshed name or
    /// photo updates the page in place instead of starting it over.
    private var phaseID: String {
        switch session.phase {
        case .launching: "launching"
        case .anonymous: "anonymous"
        case .signedIn(let user): user.id.rawValue
        }
    }

    private var loading: some View {
        AccountSkeleton(businessName: chrome.chrome?.name ?? "")
    }

    @ViewBuilder
    private func destination(_ route: AccountRoute) -> some View {
        AccountRouteDestination(route: route, challenges: loadedChallenges, startsPasskey: startsPasskey) { await model?.load() }
    }

    /// Whether the signed-in person has a passkey yet, where the card offers
    /// one; quiet on failure (the offer stays hidden).
    private func loadPasskeyStatus() async {
        guard offersPasskey, case .signedIn = session.phase else {
            needsPasskey = false
            return
        }
        guard path.isEmpty, presentedRoute == nil else { return }
        startsPasskey = false
        guard let result = try? await session.client.run(AccountPasskeyStatusQuery()),
              let passkeys = result.me?.passkeys else { return }
        needsPasskey = passkeys.isEmpty
    }

    private var loadedChallenges: [ChallengesModel.ChallengeItem] {
        if case .loaded(let p) = model?.status { return p.challenges }
        return []
    }

    /// Signed out: the business's own sign-in page, its mark, what an
    /// account here holds, and its Schedule to browse instead.
    private var signInPrompt: some View {
        ScrollView {
            BusinessSignInPrompt(
                businessName: chrome.chrome?.name,
                iconURL: chrome.chrome?.iconURL,
                onSignIn: { session.requestSignIn(.mySessions) },
                onBrowse: browse
            )
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The Schedule tab instead, where the host has one.
    private var browse: (@MainActor () -> Void)? {
        guard router.offers(.schedule) else { return nil }
        return { router.selection = .schedule }
    }

    @ViewBuilder
    private func content(_ model: AccountModel) -> some View {
        LoadingView(model.status, retry: { Task { await model.load() } }) { payload in
            ScrollView {
                // Spacing 0: each block puts its space under itself, so the
                // sections that hide (teams, balances, purchases, challenges)
                // leave no gap behind.
                VStack(alignment: .leading, spacing: 0) {
                    summaryCard
                        .padding(.bottom, SessionsSpacing.xl)
                    if let upcoming {
                        upcomingSection(upcoming)
                            .padding(.bottom, SessionsSpacing.xl)
                    }
                    MyTeamsSection(businessHandle: session.handle)
                    OutstandingBalancesSection(refreshID: refreshID)
                    purchasesSection(payload)
                        .modifier(SelfHidingSectionPadding())
                    challengesSection(payload)
                        .modifier(SelfHidingSectionPadding())
                    linksSection
                        .padding(.bottom, SessionsSpacing.xl)
                    // The app and its version, as every Sessions app's
                    // settings end.
                    SessionsAppAbout()
                        .sessionsCardSurface(padding: SessionsSpacing.md)
                }
                .selfHidingSectionSpacing(SessionsSpacing.xl)
                .padding()
            }
            .refreshable {
                refreshID += 1
                async let account: Void = model.load()
                async let card: Void? = summary?.load()
                async let bookings: Void? = upcoming?.reload()
                _ = await (account, card, bookings)
            }
            .toast(Binding(get: { model.notice }, set: { model.notice = $0 }))
        } empty: {
            EmptyView()
        } skeleton: {
            AccountSkeleton(businessName: chrome.chrome?.name ?? "")
        }
    }

    /// Changes when a pass is waiting to open or the account finishes
    /// loading, so whichever comes second opens it.
    private var redeemLinkReady: Bool {
        guard redeemGiftCardCode != nil, chrome.chrome != nil, case .loaded = model?.status else { return false }
        return true
    }

    private var pendingHoldingKey: String {
        let loaded = if case .loaded = model?.status { true } else { false }
        return "\(router.pendingHoldingID?.rawValue ?? "")-\(loaded)"
    }

    /// The pass's own details, else (not loaded, or gone) the purchases.
    private func openHolding(_ id: ID) {
        if case .loaded(let payload) = model?.status,
           let purchase = payload.purchases.first(where: { $0.id == id }) {
            show(.purchase(purchase))
        } else {
            show(.purchases)
        }
    }

    @ViewBuilder
    private var summaryCard: some View {
        if let summary, let business = chrome.chrome {
            HomeAccountCard(
                model: summary,
                businessName: business.name,
                businessIconURL: business.iconURL,
                assetBaseURL: session.origin,
                // The device's zone, as every session time reads (#4086).
                timeZone: .autoupdatingCurrent,
                currencyCode: verticals.currencyCode,
                actions: HomeAccountCardActions(
                    onOpenSession: { id, title in openSession(id, title: title) },
                    // "Book more": the business's Schedule tab — or, with no
                    // tab to switch to, the business's page on Sessions, as
                    // the web embed's card links without a `schedule-url`.
                    onOpenSchedule: { showSchedule() },
                    // This is their account: no way "back" to it.
                    onOpenAccount: nil,
                    onOpenPurchases: { open(.purchases) },
                    onOpenProducts: {
                        if router.offers(.home) { router.showProducts() } else { openOnSessions("products") }
                    },
                    onOpenChallenge: { id in
                        if presentation == .push {
                            path.append(VerticalsRoute.challenge(id: id, name: nil))
                        } else {
                            open(.challengeID(id))
                        }
                    },
                    // Everything booked here: Account › Schedule.
                    onOpenBookings: { open(.schedule) },
                    onOpenHolding: { id in openHolding(id) },
                    onOpenSettings: { open(.settings) },
                    onSignOut: { Task { await session.signOut() } },
                    // No passkey yet: Add opens Account settings with the
                    // passkey sheet started.
                    onAddPasskey: needsPasskey
                        ? {
                            startsPasskey = true
                            open(.settings)
                        }
                        : nil
                )
            )
        }
    }

    /// A row that opens `route`: a link in the account's own stack, a button
    /// that opens it over the account otherwise.
    @ViewBuilder
    private func routeLink(_ route: AccountRoute, @ViewBuilder label: () -> some View) -> some View {
        if presentation == .push {
            NavigationLink(value: route, label: label)
        } else {
            Button { open(route) } label: { label().contentShape(Rectangle()) }
        }
    }

    /// A session the card names: pushed here, or in the session sheet.
    private func openSession(_ id: ID, title: String) {
        if presentation == .push {
            path.append(BuyerRoute.session(id: id, handle: session.handle, title: title))
        } else {
            carousel.present(items: [SessionRef(id: id, handle: session.handle, title: title, startAt: .now, endAt: nil)], selection: id)
        }
    }

    /// The business's Schedule: its tab, else its page on Sessions.
    private func showSchedule() {
        if router.offers(.schedule) { router.selection = .schedule } else { openOnSessions(nil) }
    }

    /// The business's own page on Sessions (`/@handle/<page>`).
    private func openOnSessions(_ page: String?) {
        var url = session.origin.appending(path: "@\(session.handle)")
        if let page { url.append(path: page) }
        openURL(url)
    }

    /// The viewer's upcoming bookings here, as the schedule lists them.
    private func upcomingSection(_ schedule: AccountScheduleModel) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            MyScheduleContent(schedule: schedule, mode: .list, fixedWindow: true)
        }
    }

    /// Always shown, as on Android and the web: with nothing bought, the
    /// section says where passes will land rather than vanishing.
    private func purchasesSection(_ payload: AccountModel.Payload) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SectionHeader(L10n.string("account.products"))
            if payload.purchases.isEmpty {
                SessionsEmptyState(
                    L10n.string("account.products.empty.title"),
                    message: L10n.string("account.products.empty.message"),
                    systemImage: "ticket",
                    compact: true
                )
            } else {
                ForEach(payload.purchases) { purchase in
                    routeLink(AccountRoute.purchase(purchase)) {
                        PurchaseCard(row: purchase)
                    }
                    .buttonStyle(.plain)
                    .purchasePeek(purchase) { open(.purchase(purchase)) }
                }
            }
        }
    }

    @ViewBuilder
    private func challengesSection(_ payload: AccountModel.Payload) -> some View {
        if !payload.challenges.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SectionHeader(L10n.string("account.challenges"))
                ForEach(payload.challenges) { item in
                    routeLink(AccountRoute.challenge(item)) {
                        ChallengeProgressCard(item: item)
                    }
                    .buttonStyle(.plain)
                    // A press and hold: the challenge larger — its dates,
                    // how far along, what it asks — with View challenge.
                    .sessionsPeek {
                        Button { open(.challenge(item)) } label: {
                            Label(L10n.string("challenges.view"), systemImage: "trophy")
                        }
                    } preview: {
                        ChallengePeek(item: item)
                    }
                }
            }
        }
    }

    private var linksSection: some View {
        VStack(spacing: 0) {
            // Their own schedule here, above what they bought, as the web's
            // account links list it.
            routeLink(AccountRoute.schedule) {
                AccountLinkRow(title: L10n.string("account.scheduleLink"), systemImage: "calendar.badge.checkmark")
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 52)
            // Everything bought here, live or spent, as the web's account
            // Purchases page lists it.
            routeLink(AccountRoute.purchases) {
                AccountLinkRow(title: L10n.string("account.purchases"), systemImage: "bag")
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 52)
            // A business that sells no gift cards has none to redeem.
            if chrome.chrome?.hasGiftCards == true {
                Button {
                    redeeming = RedeemGiftCardRequest()
                } label: {
                    AccountLinkRow(title: L10n.string("giftcard.redeem.title"), systemImage: "giftcard")
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 52)
            }
            routeLink(AccountRoute.reviews) {
                AccountLinkRow(title: MyReviewsView.rowTitle, systemImage: "star.bubble")
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 52)
            routeLink(AccountRoute.alerts) {
                AccountLinkRow(title: MyAlertsView.rowTitle, systemImage: "bell")
            }
            .buttonStyle(.plain)
        }
        .sessionsCardSurface(padding: 0)
        .sheet(item: $redeeming) { request in
            if let business = chrome.chrome {
                RedeemGiftCardSheet(
                    model: RedeemGiftCardModel(client: session.client, businessId: business.id, code: request.code),
                    issuer: ProductCardIssuer(name: business.name, iconURL: business.iconURL),
                    onRedeemed: { await model?.load() }
                )
                .brandTheme(brand)
                .tint(brand.accentTextColor)
            }
        }
    }
}

// MARK: - Cards

/// The account hub while it loads: the account card's shape, in the loaded
/// screen's stack and paddings, so nothing moves when the account arrives.
private struct AccountSkeleton: View {
    var businessName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                HomeAccountCardPlaceholder(businessName: businessName)
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }
}

/// The shared booking-row skeleton, under the name this app's lists use.
typealias BookingCardSkeleton = BookingRowCardSkeleton

/// A booking in the account lists: the shared ``BookingRowCard`` Go draws
/// too, so a booking reads the same in both apps.
struct BookingCard: View {
    let row: AccountModel.BookingRow

    var body: some View {
        BookingRowCard(
            title: row.title,
            startAt: row.startAt?.date,
            locationName: row.locationName,
            status: status,
            matchup: row.matchup,
            staff: row.staffFaces,
            // The app is the business's own: its mark rides the faces
            // without its name joining the place line.
            mark: row.business
        )
    }

    /// A league fixture's confirmed booking is the normal case and carries no
    /// badge (league-match-rows.md, "The account schedule"); every other
    /// booking keeps its status.
    private var status: BookingRowCard.Status? {
        // A confirmed place is the normal case, as in Go: only a waitlist
        // or an offer is called out.
        if row.status == "confirmed" { return nil }
        return .init(AccountStatus.label(row.status), tone: AccountStatus.bookingTone(row.status))
    }
}

private struct ChallengeProgressCard: View {
    let item: ChallengesModel.ChallengeItem

    var body: some View {
        SessionsCard {
            HStack(spacing: SessionsSpacing.md) {
                if let progress = item.progress {
                    ProgressRing(progress: progress.fraction, lineWidth: 6) {
                        Text("\(Int((progress.fraction * 100).rounded()))%")
                            .font(.caption2.weight(.bold))
                    }
                    .frame(width: 48, height: 48)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Text(item.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(.primary)
                    if let progress = item.progress {
                        Text(progress.isComplete
                            ? L10n.string("challenges.progress.complete")
                            : "\(progress.completed) of \(item.goalSessionCount) sessions")
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// A challenge, larger: when it runs, its ring and how many sessions are
/// done, and what it asks.
private struct ChallengePeek: View {
    let item: ChallengesModel.ChallengeItem

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SessionsPeekCaption(
                eyebrow: ChallengeFormat.dateRange(item.startAt, item.endAt),
                title: item.name,
                subtitle: item.description?.nilIfBlank
            ) {
                if let progress = item.progress {
                    HStack(spacing: SessionsSpacing.md) {
                        ProgressRing(progress: progress.fraction, lineWidth: 8) {
                            Text("\(Int((progress.fraction * 100).rounded()))%")
                                .font(.caption.weight(.bold))
                        }
                        .frame(width: 64, height: 64)
                        Text(progress.isComplete
                            ? L10n.string("challenges.progress.complete")
                            : "\(progress.completed) / \(item.goalSessionCount)")
                            .font(SessionsTypography.sectionTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .monospacedDigit()
                    }
                    .padding(.top, SessionsSpacing.sm)
                }
            }
        }
    }
}

private struct AccountLinkRow: View {
    @Environment(\.brandTheme) private var brand
    let title: String
    let systemImage: String
    var tint: Color?

    var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: systemImage)
                .frame(width: 24)
                .foregroundStyle(tint ?? brand.accentTextColor)
            Text(title)
                .foregroundStyle(tint ?? .primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .padding(SessionsSpacing.lg)
        .contentShape(Rectangle())
    }
}

// MARK: - Status mapping

enum AccountStatus {
    static func label(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ").capitalized
    }

    static func bookingTone(_ raw: String) -> StatusBadge.Tone {
        switch raw {
        case "confirmed": return .positive
        case "waitlisted": return .warning
        case "offered": return .accent
        case "cancelled": return .neutral
        default: return .neutral
        }
    }

    static func purchaseTone(_ raw: String) -> StatusBadge.Tone {
        switch raw {
        case "active": return .positive
        case "pastDue", "unpaid", "incomplete", "paymentActionRequired": return .critical
        case "expired", "exhausted", "redeemed", "cancelled": return .neutral
        default: return .neutral
        }
    }
}
#endif
