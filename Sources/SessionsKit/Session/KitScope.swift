#if canImport(UIKit)
import SwiftUI
import SessionsAccount
import SessionsBuyer
import SessionsDesignSystem
import SessionsHomeBlocks
import SessionsModels
import SessionsVerticals

extension View {
    /// Puts a Kit element inside its business: the connection the
    /// configuration names, its own hosts for the shared screens, the
    /// resolved theme, and the session sheet and toasts the kit presents.
    func kitScope() -> some View {
        modifier(KitScope())
    }
}

/// See ``SwiftUICore/View/kitScope()``. Only the element's own subtree (and
/// the sheets it opens) is themed: the host's screens around it keep their look.
private struct KitScope: ViewModifier {
    @Environment(\.kitConfiguration) private var configuration

    @ViewBuilder
    func body(content: Content) -> some View {
        let kit = Sessions.connection(for: configuration)
        if let account = kit.account {
            content.modifier(KitScopedContent(kit: kit, account: account))
        } else {
            // No usable business: nothing to show (the console says why, once).
            EmptyView()
        }
    }
}

/// The element's theme as it stands, read by its hosts when they raise the
/// sign-in — so the sheet wears the element's theme, not another's.
@MainActor
private final class KitScopeTheme {
    var current: KitResolvedTheme?
}

private struct KitScopedContent: ViewModifier {
    let kit: Sessions
    let account: KitAccount

    @Environment(\.kitThemeOverride) private var themeOverride
    @Environment(\.colorScheme) private var colorScheme
    @State private var presenterID = UUID()
    @State private var carousel = CarouselPresenter()
    @State private var themeBox = KitScopeTheme()
    @State private var hosts: KitHosts?

    /// One toast window for the whole kit, however many elements are up.
    static let toasts = ToastCenter()

    private var theme: KitResolvedTheme {
        (themeOverride ?? kit.configuration.theme ?? .business).resolved(
            scheme: colorScheme == .dark ? .dark : .light,
            appAccent: KitThemeResolver.hostAccent,
            business: account.chrome.chrome?.brand
        )
    }

    private var isPresenter: Bool { account.isPresenter(presenterID) }

    func body(content: Content) -> some View {
        let theme = self.theme
        let hosts = self.hosts ?? makeHosts()
        content
            // The element's session sheet, in its theme.
            .sheet(item: carouselBinding) { presentation in
                KitSessionSheet(session: presentation.items.first { $0.id == presentation.initialSelection }
                    ?? SessionRef(id: presentation.initialSelection, handle: account.business, title: "", startAt: .now, endAt: nil)
                ) { carousel.dismiss() }
                    .kitEnvironment(account: account, hosts: hosts, carousel: carousel, theme: theme)
            }
            .sessionsToasts(Self.toasts, isActive: isPresenter)
            .kitEnvironment(account: account, hosts: hosts, carousel: carousel, theme: theme)
            .environment(\.sessionsKit, kit)
            .onAppear {
                if self.hosts == nil { self.hosts = hosts }
                themeBox.current = theme
                if let merchant = kit.configuration.applePayMerchantID { account.applePayMerchantID = merchant }
                account.presenterAppeared(presenterID)
            }
            .onDisappear { account.presenterDisappeared(presenterID) }
            .onChange(of: theme) { _, theme in themeBox.current = theme }
    }

    private func makeHosts() -> KitHosts {
        let box = themeBox
        let fallback = theme
        return account.makeHosts(theme: { box.current ?? fallback })
    }

    private var carouselBinding: Binding<CarouselPresenter.Presentation?> {
        Binding(get: { carousel.current }, set: { if $0 == nil { carousel.dismiss() } })
    }
}

extension View {
    /// The environment the shared screens read, for an element and for each
    /// sheet it presents.
    func kitEnvironment(account: KitAccount, hosts: KitHosts, carousel: CarouselPresenter, theme: KitResolvedTheme) -> some View {
        let brand = theme.brand
        let chrome = account.chrome
        return self
            // Nothing pushes onto the host's navigation: what an element
            // leads to opens over it.
            .environment(\.buyerPresentation, .sheet)
            .environment(\.verticalsLinkPresentation, .sheet)
            .environment(hosts.buyer)
            .environment(hosts.verticals)
            .environment(account.accountHost)
            .environment(account.router)
            .environment(chrome)
            .environment(carousel)
            .environment(\.businessVocabulary, chrome.vocabulary)
            .environment(\.productCardIssuer, chrome.chrome.map { ProductCardIssuer(name: $0.name, iconURL: $0.iconURL) })
            .environment(\.verticalsBusinessHandle, account.business)
            .environment(\.verticalsSessionPage, VerticalsSessionPage { id, title, handle in
                SessionDetailView(sessionId: id, handle: handle, title: title)
            })
            // The account card wears the theme's colours, not Sessions' purple.
            .environment(\.sessionsAccountCardTone, .brand)
            .fontDesign(theme.fontDesign)
            .brandTheme(brand)
            .tint(brand.accentTextColor)
            // Photos and covers come back host-relative. Outside
            // `brandTheme`, so its font loader sees the origin too.
            .environment(\.sessionsAssetOrigin, account.environment.origin)
    }
}

/// A session over the host's screen: its page in a stack of its own, closed
/// with the X. Booking, the spot picker, contracts and checkout run on from it.
struct KitSessionSheet: View {
    let session: SessionRef
    let onClose: () -> Void
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            SessionDetailView(
                sessionId: session.id,
                handle: session.handle,
                title: session.title,
                preview: session.preview
            )
            .navigationDestination(for: BuyerRoute.self) { route in
                if case .session(let id, let handle, let title, let preview) = route {
                    SessionDetailView(sessionId: id, handle: handle, title: title, preview: preview.value)
                }
            }
            .verticalsDestinations()
            .toolbar { SessionsCloseToolbarItem { onClose() } }
        }
        .presentationBackground(brand.surfaceSecondaryBackground)
        .presentationDragIndicator(.visible)
        // The sheet's own chrome in the theme's scheme, not the host window's.
        .preferredColorScheme(brand.preferredColorScheme)
    }
}

/// What a handled link opens (``Sessions/handle(url:)``), as its own sheet.
struct KitLinkSheet: View {
    let link: KitLink
    let business: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(BuyerHost.self) private var host

    var body: some View {
        Group {
            switch link {
            case .session(let id):
                KitSessionSheet(session: SessionRef(id: id, handle: business, title: "", startAt: .now, endAt: nil)) { dismiss() }
            case .teamInvite(let token):
                TeamInviteSheet(token: token) { purpose in
                    host.requestSignIn(.purpose(purpose))
                }
            case .familyInvite(let token):
                NavigationStack {
                    FamilyInviteView(token: token) { dismiss() }
                }
            case .account(let page):
                NavigationStack {
                    Group {
                        if let route = page.route {
                            AccountRouteDestination(route: route)
                        } else {
                            BuyerAccountView(showsUpcoming: true)
                        }
                    }
                    .toolbar { SessionsCloseToolbarItem { dismiss() } }
                }
            case .redeemGiftCard(let code):
                NavigationStack {
                    BuyerAccountView(showsUpcoming: true, redeemGiftCardCode: code)
                        .toolbar { SessionsCloseToolbarItem { dismiss() } }
                }
            }
        }
        .presentationBackground(brand.surfaceSecondaryBackground)
    }
}

private extension AccountLink {
    /// The account page a link names; nil for the account itself.
    var route: AccountRoute? {
        switch self {
        case .home: nil
        case .schedule: .schedule
        case .purchases: .purchases
        case .settings: .settings
        case .reviews: .reviews
        case .alerts: .alerts
        }
    }
}
#endif
