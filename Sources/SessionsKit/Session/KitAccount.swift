#if canImport(UIKit)
import Foundation
import Observation
import SwiftUI
import UIKit
import SessionsAccount
import SessionsAuth
import SessionsBuyer
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// One business's session inside the host app: the shared ``BuyerSession``
/// (restore, sign-in, sign-out — the white label's too), its token in the
/// host's keychain, a token the host handed in, the business's chrome, and
/// what the kit reports to the host. One per business and environment,
/// shared by every element and `.sessions(…)` that names it.
@MainActor
@Observable
final class KitAccount {
    let business: String
    let environment: SessionsEnvironment
    let session: BuyerSession
    let chrome: BusinessChromeModel
    /// The buyer screens' links to tabs: the kit has none, so they're left out.
    let router = BuyerRouter(.schedule, tabs: [])

    /// The last thing that happened here, for the host's `.onSessions…`
    /// callbacks — this business's alone.
    private(set) var latestEvent: KitPostedEvent?

    /// Rebuilt once the business loads, so balances and preferences are
    /// scoped to its id.
    private(set) var accountHost: AccountHost!

    @ObservationIgnored let client: GraphQLClient
    @ObservationIgnored private let tokens: any SessionStore
    @ObservationIgnored private let responseCache: GraphQLResponseCache
    @ObservationIgnored private let renewal: SessionRenewal
    @ObservationIgnored let hostToken: KitHostToken
    /// The sign-in sheet is up: a second request (from another element on
    /// screen) joins it rather than raising another.
    @ObservationIgnored private var presentingSignIn = false

    private static var accounts: [String: KitAccount] = [:]

    /// The account for `business` in `environment`, made once.
    static func shared(business: String, environment: SessionsEnvironment) -> KitAccount {
        let key = environment.keychainService(business: business)
        if let existing = accounts[key] { return existing }
        let account = KitAccount(business: business, environment: environment)
        accounts[key] = account
        return account
    }

    /// `tokens`, `responseCache` and `startsAutomatically` are for tests: an
    /// app's account keeps its session in the keychain and starts at once.
    init(
        business: String,
        environment: SessionsEnvironment,
        tokens: (any SessionStore)? = nil,
        responseCache: GraphQLResponseCache = .shared,
        startsAutomatically: Bool = true
    ) {
        self.business = business
        self.environment = environment
        // The host app's own keychain, one item per business and environment:
        // a business's app never shares Sessions' keychain group.
        let tokens: any SessionStore = tokens ?? TokenStore(service: environment.keychainService(business: business))
        let renewal = SessionRenewal(endpoint: environment.graphQLEndpoint, tokens: tokens)
        let hostToken = KitHostToken()
        // The kit's own session renews through the shared renewal; a token
        // the host handed in is sent as it is and never renewed.
        let client = GraphQLClient(
            endpoint: environment.graphQLEndpoint,
            tokenProvider: {
                if let host = await hostToken.current() { return host }
                return await renewal.token()
            },
            tokenRefresher: { rejected in
                if await hostToken.refuse(rejected) { return nil }
                return try await renewal.refresh(rejected: rejected)
            },
            cacheScope: {
                if let host = await hostToken.scope() { return host }
                return await renewal.cacheScope()
            },
            cache: responseCache
        )
        self.tokens = tokens
        self.responseCache = responseCache
        self.renewal = renewal
        self.hostToken = hostToken
        self.client = client
        let auth = AuthClient(graphQL: client, tokens: tokens, renewal: renewal)
        self.session = BuyerSession(client: client, authClient: auth, tokens: tokens, origin: environment.origin)
        self.chrome = BusinessChromeModel(client: client, handle: business)
        self.accountHost = makeAccountHost()
        session.hooks = hooks
        let forgotten: @Sendable () async -> Void = { [weak self] in await self?.hostTokenForgotten() }
        Task { await hostToken.onForgotten(forgotten) }
        if startsAutomatically { Task { [weak self] in await self?.start() } }
    }

    var user: SessionsUser? {
        guard case .signedIn(let user) = session.phase else { return nil }
        return SessionsUser(id: user.id.rawValue, email: user.email.isEmpty ? nil : user.email, name: user.name)
    }

    /// The kit's part of the shared session's steps.
    private var hooks: BuyerSession.Hooks {
        var hooks = BuyerSession.Hooks()
        // A refused host token is forgotten as the host's, never by clearing
        // the kit's own keychain item.
        hooks.forgetSession = { [weak self] in
            guard let self else { return }
            if await hostToken.isSet {
                await hostToken.forget()
            } else {
                try? await tokens.clear()
            }
        }
        return hooks
    }

    // MARK: Launch

    private func start() async {
        async let business: Void = loadBusiness()
        async let account: Void = session.restore()
        _ = await (business, account)
    }

    private func loadBusiness() async {
        await chrome.load()
        accountHost = makeAccountHost()
    }

    // MARK: Signing in and out

    /// Presents the sign-in over whatever is on screen, in `theme` (the
    /// element's that asked), then runs `then` once the person is signed in
    /// and the sheet has gone — never if they close it. A request while the
    /// sheet is up joins it: two elements never raise two sheets.
    func requestSignIn(_ intent: BuyerSignInIntent, then: (@MainActor () -> Void)?, theme: KitResolvedTheme) {
        session.requestSignIn(intent, then: then)
        guard !presentingSignIn else { return }
        presentingSignIn = true
        let brand = theme.brand
        KitSheetRelay.present(
            signInView(purpose: intent.purpose)
                .fontDesign(theme.fontDesign)
                .brandTheme(brand)
                // Outside `brandTheme`, so its font loader sees the origin.
                .environment(\.sessionsAssetOrigin, environment.origin)
                .tint(brand.accentTextColor)
                // The sheet's own chrome (and keyboard) in the theme's scheme.
                .preferredColorScheme(brand.preferredColorScheme)
        ) { [weak self] in
            self?.presentingSignIn = false
            self?.session.pendingSignIn = nil
            self?.session.signInSheetDidDismiss()
        }
    }

    private func handleSignIn() async {
        await session.handleSignIn()
        if let user { post(.signedIn(user)) }
    }

    /// Ends the kit's own session on the server; a host-handed token is only
    /// forgotten here, since the host owns it.
    func signOut() async {
        if await hostToken.isSet {
            await forgetLocally()
        } else {
            await session.signOut()
        }
    }

    /// See ``Sessions/setAuthToken(_:)``.
    func setAuthToken(_ token: String?) async {
        guard let token, !token.isEmpty else {
            await forgetLocally()
            return
        }
        guard await hostToken.set(token) else { return }
        await client.primeCacheScope()
        await session.loadMe()
        if let user { post(.signedIn(user)) }
    }

    /// Forgets every session here — the host's token, the kit's own and the
    /// answers kept for them — without asking the server.
    private func forgetLocally() async {
        await hostToken.forget()
        try? await tokens.clear()
        responseCache.removeAll()
        await client.primeCacheScope()
        session.showSignedOut()
    }

    /// The host's token lapsed or was refused: signed out, until it hands in
    /// a fresh one.
    private func hostTokenForgotten() async {
        await client.primeCacheScope()
        session.showSignedOut()
    }

    /// The sign-in sheet, in the business's name: an emailed code, never a
    /// passkey (a business's own app can't use Sessions' `webcredentials`).
    func signInView(purpose: SignInPurpose?) -> SignInView {
        SignInView(
            purpose: purpose,
            identity: chrome.chrome.map { .business(name: $0.name, iconURL: $0.iconURL) } ?? .sessions,
            authClient: session.authClient,
            webcredentialsDomain: nil,
            onSignedIn: { [weak self] in await self?.handleSignIn() },
            onCancel: { [weak self] in self?.session.pendingSignIn = nil }
        )
    }

    // MARK: Presenters

    /// The elements on screen, most recently shown last. Only the last
    /// keeps the kit's toast window, so a toast shows once.
    private(set) var presenters: [UUID] = []

    func presenterAppeared(_ id: UUID) {
        presenters.removeAll { $0 == id }
        presenters.append(id)
    }

    func presenterDisappeared(_ id: UUID) {
        presenters.removeAll { $0 == id }
    }

    func isPresenter(_ id: UUID) -> Bool { presenters.last == id }

    // MARK: Events

    func post(_ event: KitEvent) {
        latestEvent = KitPostedEvent(event: event)
    }

    // MARK: Links

    /// See ``Sessions/handle(url:)``. What a link opens wears `theme`.
    func handle(_ url: URL, theme: SessionsTheme) -> Bool {
        // Campaign labels ride every checkout's `attribution`.
        AttributionStore.shared.capture(url)
        guard let link = KitLink.resolve(url, host: environment.host, business: business) else { return false }
        // The bands a hand-off quoted (`?tickets=`), for the booking the
        // session's sheet opens, as the web's sheet reads them.
        if case .session(let id) = link { TicketHandOff.shared.offer(from: url, for: id) }
        let resolved = resolvedTheme(theme)
        // An account page is the person's own: signed out, the sign-in comes first.
        if case .account = link, user == nil {
            requestSignIn(.mySessions, then: { [weak self] in self?.present(link, theme: resolved) }, theme: resolved)
        } else {
            present(link, theme: resolved)
        }
        return true
    }

    private func present(_ link: KitLink, theme: KitResolvedTheme) {
        let carousel = CarouselPresenter()
        let hosts = makeHosts(theme: { theme })
        KitSheetRelay.present(
            KitLinkSheet(link: link, business: business)
                .kitEnvironment(account: self, hosts: hosts, carousel: carousel, theme: theme)
                .preferredColorScheme(theme.brand.preferredColorScheme)
        ) {}
    }

    /// `theme` in the appearance the app is showing now.
    func resolvedTheme(_ theme: SessionsTheme) -> KitResolvedTheme {
        let style = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .traitCollection.userInterfaceStyle ?? .light
        return theme.resolved(
            scheme: style == .dark ? .dark : .light,
            appAccent: KitThemeResolver.hostAccent,
            business: chrome.chrome?.brand
        )
    }

    // MARK: Hosts

    /// The hosts one element's screens reach back through. Each element has
    /// its own, so the sign-in it raises wears its theme.
    func makeHosts(theme: @escaping @MainActor () -> KitResolvedTheme) -> KitHosts {
        KitHosts(buyer: makeBuyerHost(theme: theme), verticals: makeVerticalsHost(theme: theme))
    }

    private func makeBuyerHost(theme: @escaping @MainActor () -> KitResolvedTheme) -> BuyerHost {
        BuyerHost(
            client: client,
            origin: environment.origin,
            handle: { [business] in business },
            phase: { [weak self] in self?.session.phase ?? .anonymous },
            requestSignIn: { [weak self] intent, then in self?.requestSignIn(intent, then: then, theme: theme()) },
            signInView: { [weak self] purpose in
                guard let self else { return AnyView(EmptyView()) }
                return AnyView(self.signInView(purpose: purpose))
            },
            signOut: { [weak self] in await self?.signOut() },
            booked: { [weak self] event in
                self?.post(.booked(SessionsBooking(
                    sessionID: event.sessionID.rawValue,
                    bookingID: event.bookingID?.rawValue,
                    title: event.title,
                    startsAt: event.startAt,
                    isWaitlisted: event.waitlisted
                )))
            },
            purchased: { [weak self] event in
                self?.post(.purchased(SessionsPurchase(
                    productID: event.productID.rawValue,
                    productName: event.productName
                )))
            }
        )
    }

    private func makeVerticalsHost(theme: @escaping @MainActor () -> KitResolvedTheme) -> VerticalsHost {
        VerticalsHost(
            client: client,
            webOrigin: environment.origin,
            isSignedIn: { [weak self] in self?.user != nil },
            requestSignIn: { [weak self] purpose, then in
                self?.requestSignIn(purpose.map { .purpose($0) } ?? .browse, then: then, theme: theme())
            },
            presentPayment: { [weak self] request in
                guard let self else { return .canceled }
                return await self.checkout(request.publishableKey).presentPayment(request)
            },
            presentSetup: { [weak self] request in
                guard let self else { return .canceled }
                return await self.checkout(request.publishableKey).presentSetup(request)
            },
            businessClient: { [weak self] handle in
                guard let self else { return GraphQLClient(endpoint: SessionsEnvironment.production.graphQLEndpoint) }
                return self.businessClient(handle: handle)
            },
            // A guest's "Create account" on a confirmation. No `signInView`:
            // the kit raises its sign-in over whatever is on screen, the
            // confirmation's sheet included, through `requestSignIn`.
            sendCreateAccountCode: { [weak self] email, name in
                guard let self else { return SignInAccountStart(email: email, name: name, error: nil) }
                return await self.session.authClient.sendCreateAccountCode(email: email, name: name)
            }
        )
    }

    private func makeAccountHost() -> AccountHost {
        AccountHost(
            client: client,
            origin: environment.origin,
            relyingPartyIdentifier: environment.host.split(separator: ".").suffix(2).joined(separator: "."),
            supportsPasskeys: false,
            businessId: chrome.chrome?.id,
            onProfileChanged: { [weak self] in await self?.session.refreshProfile() },
            presentPayment: { [weak self] request in
                guard let self else { return .canceled }
                return await self.checkout(request.publishableKey).presentPayment(request)
            }
        )
    }

    /// The host's Apple Pay merchant ID, from its configuration.
    @ObservationIgnored var applePayMerchantID: String?

    /// Stripe's sheet for a purchase, with Apple Pay when the host gave a
    /// merchant ID.
    private func checkout(_ publishableKey: String) -> CheckoutCoordinator {
        CheckoutCoordinator(
            client: client,
            publishableKey: publishableKey,
            merchantName: chrome.chrome?.name ?? "Sessions",
            applePay: applePayMerchantID.map {
                CheckoutCoordinator.ApplePay(merchantID: $0, countryCode: KitAccount.countryCode(currency: "CAD"))
            }
        )
    }

    /// The business's `/@handle/api/graphql`, where the server pins the
    /// business, routed to a preview like the root endpoint and sending the
    /// same token as the root client.
    private func businessClient(handle: String) -> GraphQLClient {
        let path = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
        var components = URLComponents(url: environment.origin.appending(path: "@\(path)/api/graphql"), resolvingAgainstBaseURL: false)!
        if let token = environment.previewToken { components.queryItems = [URLQueryItem(name: "debug", value: token)] }
        let hostToken = self.hostToken
        let renewal = self.renewal
        return GraphQLClient(
            endpoint: components.url!,
            tokenProvider: {
                if let host = await hostToken.current() { return host }
                return await renewal.token()
            },
            tokenRefresher: { rejected in
                if await hostToken.refuse(rejected) { return nil }
                return try await renewal.refresh(rejected: rejected)
            },
            cacheScope: {
                if let host = await hostToken.scope() { return host }
                return await renewal.cacheScope()
            },
            cache: responseCache
        )
    }

    /// The country Apple Pay names as the seller's, from the currency the
    /// business charges in.
    static func countryCode(currency: String) -> String {
        switch currency.uppercased() {
        case "CAD": "CA"
        case "USD": "US"
        case "GBP": "GB"
        case "AUD": "AU"
        case "NZD": "NZ"
        default: Locale.current.region?.identifier ?? "US"
        }
    }
}

/// One element's hosts (see ``KitAccount/makeHosts(theme:)``).
struct KitHosts {
    let buyer: BuyerHost
    let verticals: VerticalsHost
}

/// A token the host handed in (``Sessions/setAuthToken(_:)``): held in
/// memory, sent as it is, never renewed. Once it lapses or the server
/// refuses it, it's forgotten and the kit shows the person signed out.
actor KitHostToken {
    private var token: String?
    private var forgotten: (@Sendable () async -> Void)?
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    func onForgotten(_ action: @escaping @Sendable () async -> Void) {
        forgotten = action
    }

    var isSet: Bool { token != nil }

    /// Holds `token`; false when it's the one already held (nothing to do).
    func set(_ token: String) -> Bool {
        guard token != self.token else { return false }
        self.token = token
        return true
    }

    /// The token to send, or nil — forgetting it once it has lapsed.
    func current() async -> String? {
        guard let token else { return nil }
        if let expiresAt = SessionToken.expiresAt(token), expiresAt <= now() {
            await lapse()
            return nil
        }
        return token
    }

    /// The server refused `rejected`: when it's the host's, forget it and
    /// say so (nothing to renew). False for any other token.
    func refuse(_ rejected: String) async -> Bool {
        guard token == rejected else { return false }
        await lapse()
        return true
    }

    /// Who the kept answers are for while the host's token is in use.
    func scope() -> String? {
        guard let token else { return nil }
        return SessionToken.subject(token) ?? "host"
    }

    func forget() {
        token = nil
    }

    private func lapse() async {
        token = nil
        await forgotten?()
    }
}
#endif
