import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Pages the shared flows push. An app registers them once on each
/// `NavigationStack` that can reach them with `.verticalsDestinations()`.
public enum VerticalsRoute: Hashable, Sendable {
    case league(id: ID, name: String)
    case fixture(id: ID, title: String)
    case team(id: ID, name: String)
    case booking(BookableActivity)
    case production(Production)
    case session(id: ID, title: String)
    /// A challenge's page, by id. `name` paints the title before it loads.
    case challenge(id: ID, name: String?)
    /// A pass's or membership's purchase page in the viewer's account, by the
    /// entitlement's id — with every booking made with it. `name` paints the
    /// title before it loads.
    case purchase(id: ID, name: String)
}

/// A shared page pushed with the brand of the page that pushed it.
///
/// A destination draws in the environment of the stack's root, not of the
/// view whose link pushed it. White label themes its root, so that is the
/// business's brand; Sessions Go spans businesses, so its roots (Discover, My
/// sessions) carry none, and a page a business pushed — its featured event's
/// tickets, a league, a challenge — drew in the neutral theme, its checkout
/// sheet light with the system accent. ``VerticalsLink`` carries the brand
/// across.
public struct BrandedVerticalsRoute: Hashable, Sendable {
    public let route: VerticalsRoute
    public let brand: BrandTheme
    /// The business the page was pushed from (`verticalsBusinessHandle`), so
    /// a showtime can open that business's session page: the destination
    /// draws in the stack root's environment, which in Go names none.
    public let businessHandle: String?

    public init(_ route: VerticalsRoute, brand: BrandTheme, businessHandle: String? = nil) {
        self.route = route
        self.brand = brand
        self.businessHandle = businessHandle
    }
}

/// The app's own page for one session — its description, lineup, age rule,
/// venue and FAQ, with "Get tickets" opening the ticket screen — as the
/// web's session sheet is. An app that has one sets it with
/// `.environment(\.verticalsSessionPage, …)`; a showtime then opens it
/// rather than going straight to the tickets. With none set, or no business
/// known, a showtime opens the ticket screen (``SessionBookingView``).
public struct VerticalsSessionPage: Sendable {
    let make: @MainActor @Sendable (_ id: ID, _ title: String, _ businessHandle: String) -> AnyView

    public init<Page: View>(
        @ViewBuilder _ make: @escaping @MainActor @Sendable (_ id: ID, _ title: String, _ businessHandle: String) -> Page
    ) {
        self.make = { AnyView(make($0, $1, $2)) }
    }
}

public extension EnvironmentValues {
    /// The app's session page, which a showtime opens (see ``VerticalsSessionPage``).
    @Entry var verticalsSessionPage: VerticalsSessionPage? = nil
    /// The business the views beneath belong to: a business's page in Go,
    /// the whole app in a white label. ``VerticalsLink`` carries it across
    /// the push, as it does the brand.
    @Entry var verticalsBusinessHandle: String? = nil
    /// How a ``VerticalsLink`` opens its page: pushed onto the stack it's in
    /// (the Sessions apps), or over it in a sheet with a stack of its own —
    /// Sessions Kit, whose screens sit inside a business's own app and never
    /// push onto its navigation.
    @Entry var verticalsLinkPresentation: VerticalsLinkPresentation = .push
}

/// How a ``VerticalsLink`` opens its page.
public enum VerticalsLinkPresentation: Sendable, Hashable {
    case push
    case sheet
}

/// `NavigationLink(value:)` for a shared page: pushes `route` with the brand
/// of the page the link is on. Register the stack with
/// `.verticalsDestinations()`.
public struct VerticalsLink<Label: View>: View {
    let route: VerticalsRoute
    let label: Label

    @Environment(\.brandTheme) private var brand
    @Environment(\.verticalsBusinessHandle) private var businessHandle
    @Environment(\.verticalsLinkPresentation) private var presentation
    @State private var presented = false

    public init(_ route: VerticalsRoute, @ViewBuilder label: () -> Label) {
        self.route = route
        self.label = label()
    }

    public var body: some View {
        if presentation == .push {
            NavigationLink(value: BrandedVerticalsRoute(route, brand: brand, businessHandle: businessHandle)) { label }
        } else {
            Button { presented = true } label: { label.contentShape(Rectangle()) }
                .sheet(isPresented: $presented) {
                    NavigationStack {
                        VerticalsDestination(route: route)
                            .verticalsDestinations()
                            .toolbar { SessionsCloseToolbarItem { presented = false } }
                    }
                    .brandTheme(brand)
                    .tint(brand.accentTextColor)
                    .presentationBackground(brand.surfaceSecondaryBackground)
                }
        }
    }
}

public extension View {
    func verticalsDestinations() -> some View {
        navigationDestination(for: VerticalsRoute.self) { route in
            VerticalsDestination(route: route)
        }
        .navigationDestination(for: BrandedVerticalsRoute.self) { pushed in
            BrandedVerticalsDestination(pushed: pushed)
        }
    }
}

/// A stack whose root already carries a brand (white label) keeps it; one
/// whose root carries none (Go) takes the brand the page was pushed from.
private struct BrandedVerticalsDestination: View {
    let pushed: BrandedVerticalsRoute

    @Environment(\.brandTheme) private var inherited
    @Environment(\.verticalsBusinessHandle) private var inheritedHandle

    var body: some View {
        // Go's root wears Sessions' own chrome (`.sessionsChrome()`), never
        // `.neutral`: either one means no business has branded the stack.
        Group {
            if inherited.isSessionsOwn, !pushed.brand.isSessionsOwn {
                VerticalsDestination(route: pushed.route)
                    .brandTheme(pushed.brand)
                    // The window too, so the bar, sheets and menus match the page.
                    .brandPresentationScheme(pushed.brand)
                    .tint(pushed.brand.accentTextColor)
            } else {
                VerticalsDestination(route: pushed.route)
            }
        }
        // A production's dates, pushed from a business, open that
        // business's session pages too.
        .environment(\.verticalsBusinessHandle, pushed.businessHandle ?? inheritedHandle)
    }
}

private struct VerticalsDestination: View {
    let route: VerticalsRoute

    @Environment(\.verticalsSessionPage) private var sessionPage
    @Environment(\.verticalsBusinessHandle) private var businessHandle

    var body: some View {
        switch route {
        case .league(let id, let name):
            LeagueView(leagueId: id, name: name)
        case .fixture(let id, let title):
            FixtureView(fixtureId: id, title: title)
        case .team(let id, let name):
            TeamView(teamId: id, name: name)
        case .booking(let activity):
            AppointmentBookingView(activity: activity)
        case .production(let production):
            ProductionView(production: production)
        case .session(let id, let title):
            // The event's page first, as the web's showtime link opens its
            // session sheet; its "Get tickets" opens the tickets.
            if let sessionPage, let businessHandle {
                sessionPage.make(id, title, businessHandle)
            } else {
                SessionBookingView(sessionId: id, title: title)
            }
        case .challenge(let id, let name):
            ChallengeDetailView(challengeId: id, name: name)
        case .purchase(let id, let name):
            PurchaseDetailLoader(id: id, name: name)
        }
    }
}

extension View {
    /// A sheet is presented outside the brand's environment: it neither
    /// inherits the colour scheme nor paints the brand surface. Carry both over,
    /// and the brand's sheet corner when it has set one.
    func brandedSheet(_ brand: BrandTheme) -> some View {
        let cornerRadius: CGFloat? = brand.radii.systemSheet
        return brandTheme(brand)
            .tint(brand.accentTextColor)
            .presentationBackground(brand.surfaceSecondaryBackground)
            .presentationCornerRadius(cornerRadius)
    }

    /// The sheet's own root, on the brand surface rather than the system one.
    func brandedSheetSurface(_ brand: BrandTheme) -> some View {
        scrollContentBackground(.hidden)
            .background(brand.surfaceSecondaryBackground)
    }
}

/// A short list of mutually exclusive choices, one row each with a check —
/// an inline `Picker` renders as a wheel inside a scroll view.
struct ChoiceList<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                Button {
                    selection = option.value
                } label: {
                    HStack {
                        Text(option.label)
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: SessionsSpacing.sm)
                        if option.value == selection {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(brand.accentTextColor)
                        }
                    }
                    .padding(.vertical, SessionsSpacing.sm + 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
                if index < options.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, SessionsSpacing.md)
        .sessionsCardSurface(padding: 0)
    }
}
