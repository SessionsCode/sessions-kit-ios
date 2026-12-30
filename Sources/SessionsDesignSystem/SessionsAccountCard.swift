import SwiftUI

// The one "who's signed in" card every app draws — ScoreKeep (iPhone and
// Mac), Go, white label, Polls and Business. A condensed card on the list's
// own plain surface: a "Sessions account" eyebrow with the round mark, always
// there, then the person — their photo, name and email — and a small round
// menu that holds the account's actions with Sign out last. Signed out, the
// same shape asks you to sign in. The Android twin is `SessionsAccountCard`
// in android-core.

/// The signed-in person, as the card shows them.
public struct SessionsAccountPerson: Hashable, Sendable {
    public var name: String?
    public var email: String?
    public var photoURL: URL?
    public var photoThumbHash: String?

    public init(name: String?, email: String?, photoURL: URL? = nil, photoThumbHash: String? = nil) {
        self.name = name?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        self.email = email?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        self.photoURL = photoURL
        self.photoThumbHash = photoThumbHash
    }

    /// The line that leads: the name, else the email.
    var title: String { name ?? email ?? L10n.string("account.card.signedIn", table: .signIn) }
    /// The line under it: the email, when the name led.
    var subtitle: String? { name == nil ? nil : email }
}

/// Whose colours the account card wears.
public enum SessionsAccountCardTone: Hashable, Sendable {
    /// Sessions' own: the mark in full colour on a faint wash of it, and a
    /// Sessions-purple Sign in — Sessions' own apps.
    case sessions
    /// The business's: a plain card on its surface, the mark drawn in the
    /// brand's quiet ink and Sign in in its accent — a white-label app, where
    /// Sessions' purple would clash with the business it sits inside.
    case brand
}

public extension EnvironmentValues {
    /// Set once at a white-label app's root (`.brand`); everything else keeps
    /// Sessions' own look.
    @Entry var sessionsAccountCardTone: SessionsAccountCardTone = .sessions
    /// The business whose account page the card heads, when it heads one.
    @Entry var sessionsAccountCardBusiness: SessionsAccountBusiness? = nil
}

/// The business a ``SessionsAccountCard`` sits at: the home page's "You at
/// <business>" identity, carried onto its account page. The person's photo
/// is ringed in the accent-into-ink identity gradient with the business's
/// mark pinned to it, and the card's hairline is touched with the accent at
/// its top corner over the faintest accent wash, in place of Sessions' own.
public struct SessionsAccountBusiness: Hashable, Sendable {
    public var name: String
    public var iconURL: URL?

    public init(name: String, iconURL: URL? = nil) {
        self.name = name
        self.iconURL = iconURL
    }
}

public extension View {
    /// Heads a business's account page: see ``SessionsAccountBusiness``.
    func sessionsAccountCardBusiness(_ business: SessionsAccountBusiness?) -> some View {
        environment(\.sessionsAccountCardBusiness, business)
    }
}

public enum SessionsAccountCardState: Hashable, Sendable {
    /// Not known yet: the card's shape, quiet.
    case loading
    case signedOut
    case signedIn(SessionsAccountPerson)
}

/// The account card. `onOpen` makes the person's half a button (their account
/// page); `menu` adds the app's own actions above Sign out.
public struct SessionsAccountCard<MenuItems: View>: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAccountCardTone) private var tone
    @Environment(\.sessionsApp) private var app
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.sessionsAccountCardBusiness) private var business

    private let state: SessionsAccountCardState
    private let pitch: String?
    private let onSignIn: () -> Void
    private let onSignOut: () -> Void
    private let onOpen: (() -> Void)?
    private let onAddPasskey: (() -> Void)?
    private let menuItems: MenuItems
    @ScaledMetric(relativeTo: .body) private var menuSize: CGFloat = 34
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) private var eyebrowMarkSize: CGFloat = 18

    /// - Parameter pitch: The signed-out line under "Sign in with Sessions" —
    ///   what signing in adds in this app.
    /// - Parameter onAddPasskey: Set while the person has no passkey: a
    ///   strip at the card's foot offers one (and the menu adds the item).
    public init(
        state: SessionsAccountCardState,
        pitch: String? = nil,
        onSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void,
        onOpen: (() -> Void)? = nil,
        onAddPasskey: (() -> Void)? = nil,
        @ViewBuilder menu: () -> MenuItems
    ) {
        self.state = state
        self.pitch = pitch
        self.onSignIn = onSignIn
        self.onSignOut = onSignOut
        self.onOpen = onOpen
        self.onAddPasskey = onAddPasskey
        self.menuItems = menu()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            eyebrow
            content
                // Loading → the person (or Sign in) cross-fades in place;
                // the box is the same size either way, so nothing jumps.
                .id(stateKind)
                .transition(.opacity)
            // No passkey yet: an offer on its own tint at the foot, set apart
            // from the person's details. It arrives after the card (it waits
            // on their passkeys), so it pops in rather than appearing.
            if case .signedIn = state, let onAddPasskey {
                SessionsPasskeyOfferStrip(onAdd: onAddPasskey)
                    .sessionsPopIn()
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity))
            }
        }
        .sessionsAnimation(value: onAddPasskey == nil)
        .animation(.easeInOut(duration: 0.25), value: stateKind)
        // The cross-fade is silent to VoiceOver, so say what the card settled
        // on once it stops loading (TalkBack hears it through a live region).
        .onChange(of: stateKind) { old, _ in
            guard old == 0, let settled = settledAnnouncement else { return }
            // Low priority queues it behind whatever VoiceOver is reading as
            // the screen appears, instead of cutting it off.
            var announcement = AttributedString(settled)
            announcement.accessibilitySpeechAnnouncementPriority = .low
            AccessibilityNotification.Announcement(announcement).post()
        }
        .padding(.top, SessionsSpacing.md)
        .padding(.bottom, SessionsSpacing.md)
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
            switch state {
            case .loading:
                // The loaded card's box, so nothing jumps; and Sign out
                // already, so a slow load never strands anyone.
                HStack(spacing: SessionsSpacing.md) {
                    identity(
                        avatar: Circle().fill(brand.signInControlFill).frame(width: avatarSize, height: avatarSize),
                        title: "Sessions member", subtitle: "member@example.com")
                        .redacted(reason: .placeholder)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(L10n.string("account.card.loading", table: .signIn))
                    Spacer(minLength: 0)
                    menu
                }
            case .signedOut:
                // The pill beside the words while they fit on a line; under
                // them on a narrow screen or at a large text size.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: SessionsSpacing.md) {
                        signedOutIdentity(titleLines: 1)
                        Spacer(minLength: 0)
                        signInButton
                    }
                    signedOutIdentity(titleLines: nil, below: signInButton)
                }
            case .signedIn(let person):
                HStack(spacing: SessionsSpacing.md) {
                    personButton(person)
                    menu
                }
            }
    }

    /// What VoiceOver hears when loading gives way to the person or to Sign
    /// in: the same words the settled card reads as.
    private var settledAnnouncement: String? {
        switch state {
        case .loading: nil
        case .signedOut: L10n.string("account.card.signIn.title", table: .signIn)
        case .signedIn(let person):
            L10n.format("account.card.signedInAs %@", table: .signIn,
                        [person.title, person.subtitle].compactMap { $0 }.joined(separator: ", "))
        }
    }

    /// Which of the three the card shows: a new person's details update in
    /// place, only a change of state fades.
    private var stateKind: Int {
        switch state {
        case .loading: 0
        case .signedOut: 1
        case .signedIn: 2
        }
    }

    // MARK: Parts

    /// Whose account this is: "Sessions account", beside Sessions' round
    /// mark, the same in every state and every app.
    private var eyebrow: some View {
        HStack(spacing: SessionsSpacing.xs + 2) {
            switch tone {
            case .sessions:
                SessionsMarkTile(size: eyebrowMarkSize)
            case .brand:
                // The same S, in the page's own quiet ink.
                SessionsLanesMark(size: eyebrowMarkSize)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .frame(width: eyebrowMarkSize, height: eyebrowMarkSize)
                    .background(brand.signInControlFill, in: Circle())
            }
            Text(L10n.string("account.card.eyebrow", table: .signIn))
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func signedOutIdentity(titleLines: Int?, below: (some View)? = Optional<EmptyView>.none) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string("account.card.signIn.title", table: .signIn))
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(titleLines)
                    .fixedSize(horizontal: titleLines != nil, vertical: true)
                if let pitch {
                    Text(pitch)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let below {
                    below.padding(.top, SessionsSpacing.xs)
                }
            }
        }
    }

    @ViewBuilder
    private func personButton(_ person: SessionsAccountPerson) -> some View {
        let content = HStack(spacing: SessionsSpacing.md) {
            identity(
                avatar: personAvatar(person),
                title: person.title, subtitle: person.subtitle)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    L10n.format("account.card.signedInAs %@", table: .signIn,
                                [person.title, person.subtitle].compactMap { $0 }.joined(separator: ", ")))
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        if let onOpen {
            Button(action: onOpen) { content }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.string("account.card.open.hint", table: .signIn))
        } else {
            content
        }
    }

    /// Their photo; on a business's account page, with the business's mark
    /// pinned to it, as on its home card. Plain, no ring.
    @ViewBuilder
    private func personAvatar(_ person: SessionsAccountPerson) -> some View {
        let photo = Avatar(
            name: person.name ?? person.email, url: person.photoURL,
            thumbHash: person.photoThumbHash, size: avatarSize)
        if let business {
            photo
                .overlay(alignment: .bottomTrailing) {
                    Avatar(name: business.name, url: business.iconURL, size: 18, rounded: true, brandFill: true)
                        .padding(1.5)
                        .background(brand.surfacePrimaryBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .offset(x: 5, y: 5)
                }
        } else {
            photo
        }
    }

    /// The person's name and email (or the loading stand-in), each on one
    /// line: an address trims at its end, where the part that tells two
    /// accounts apart is not.
    private func identity(avatar: some View, title: String, subtitle: String?) -> some View {
        HStack(spacing: SessionsSpacing.md) {
            avatar.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .lineLimit(1)
                }
            }
        }
    }


    /// The pill's fill in Sessions' own apps: the app's sign-in accent, else
    /// (Go) the violet of the Sessions mark.
    private var appSignInColor: Color {
        app.markPalette.signIn == nil
            ? SessionsMarkArt.fieldStops[1]
            : brand.signIn(for: app, dark: colorScheme == .dark).accentColor
    }

    private var signInButton: some View {
        Button(action: onSignIn) {
            Text(L10n.string("account.card.signIn.action", table: .signIn))
                .font(SessionsTypography.rowTitleStrong)
                // The app's own sign-in colour in Sessions' apps (Cue's green,
                // Polls' plum; Go's is Sessions' violet), the colour the sheet
                // it opens wears; inside a business's app, its accent, so the
                // card belongs to the page it's on.
                .foregroundStyle(tone == .brand ? brand.accentOnColor : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(tone == .brand ? brand.accentColor : appSignInColor, in: Capsule())
                // A 44pt target around the smaller pill.
                .padding(.vertical, 5)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    /// The account's actions, the same on every identifier: Account
    /// settings (where the card's name leads), the app's own, Sign out last.
    /// Small and round, so the way out is one tap further than the name.
    private var menu: some View {
        Menu {
            if let onOpen, case .signedIn = state {
                Button(action: onOpen) {
                    Label(
                        L10n.string("account.card.settings", table: .signIn),
                        systemImage: "gearshape")
                }
            }
            if let onAddPasskey, case .signedIn = state {
                Button(action: onAddPasskey) {
                    Label(
                        L10n.string("account.card.passkey.menu", table: .signIn),
                        systemImage: "person.badge.key")
                }
            }
            menuItems
            Divider()
            Button(role: .destructive, action: onSignOut) {
                Label(
                    L10n.string("account.card.signOut", table: .signIn),
                    systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.bold))
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: menuSize, height: menuSize)
                .background(brand.signInControlFill, in: Circle())
                // A 44pt target around the smaller circle.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L10n.string("account.card.menu", table: .signIn))
    }
}

extension SessionsAccountCard where MenuItems == EmptyView {
    public init(
        state: SessionsAccountCardState,
        pitch: String? = nil,
        onSignIn: @escaping () -> Void,
        onSignOut: @escaping () -> Void,
        onOpen: (() -> Void)? = nil,
        onAddPasskey: (() -> Void)? = nil
    ) {
        self.init(
            state: state, pitch: pitch, onSignIn: onSignIn, onSignOut: onSignOut,
            onOpen: onOpen, onAddPasskey: onAddPasskey
        ) {
            EmptyView()
        }
    }
}

extension View {
    /// Seats a ``SessionsAccountCard`` in a `List` or grouped `Form`: edge to
    /// edge in its own section, on the row's own plain surface, like the
    /// sections under it — the eyebrow's mark carries Sessions' colour.
    ///
    /// Outside a list — a scrolling page of cards — use
    /// ``sessionsAccountCardSurface()``.
    public func sessionsAccountCardRow() -> some View {
        modifier(SessionsAccountCardRow())
    }
}

private struct SessionsAccountCardRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.sessionsAccountRow)
    }
}

extension View {
    /// Seats a ``SessionsAccountCard`` on a page of cards: the brand's card
    /// surface, radius and hairline, plain like ``sessionsAccountCardRow()``.
    public func sessionsAccountCardSurface() -> some View {
        modifier(SessionsAccountCardSurface())
    }
}

private struct SessionsAccountCardSurface: ViewModifier {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAccountCardBusiness) private var business

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        if business != nil {
            // At a business: its home card's identity surface — the card
            // colour, the faintest accent wash from the top corner, and a
            // neutral hairline the accent touches there.
            content
                .background {
                    shape.fill(brand.surfacePrimaryBackground)
                        .overlay {
                            shape.fill(LinearGradient(
                                colors: [brand.accentColor.opacity(0.06), brand.accentColor.opacity(0)],
                                startPoint: .topLeading, endPoint: UnitPoint(x: 0.5, y: 0.6)))
                        }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: brand.accentColor.opacity(0.3), location: 0),
                                .init(color: brand.surfacePrimaryText.opacity(0.1), location: 0.45),
                                .init(color: brand.surfacePrimaryText.opacity(0.08), location: 1),
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1)
                }
        } else {
            sessionsSurface(content, shape: shape)
        }
    }

    private func sessionsSurface(_ content: Content, shape: RoundedRectangle) -> some View {
        content
            .background { shape.fill(brand.surfacePrimaryBackground) }
            .overlay { shape.stroke(brand.surfacePrimaryBorder.opacity(0.6), lineWidth: 0.5) }
    }
}

extension Color {
    /// A grouped list row's own surface.
    static var sessionsAccountRow: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.white
        #endif
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// "Sign in faster with a passkey", and a short Add at its end: the offer at
/// the foot of an account identifier's card while the person has no passkey
/// (`SessionsAccountCard`'s, and the white label's "You at <business>"
/// card). A neutral inset meant for a card's plain surface. Android's
/// `SessionsPasskeyOfferStrip`.
public struct SessionsPasskeyOfferStrip: View {
    @Environment(\.brandTheme) private var brand
    private let onAdd: () -> Void

    public init(onAdd: @escaping () -> Void) {
        self.onAdd = onAdd
    }

    /// "Add a passkey": the same offer as a menu item, for a card's ⋯.
    public static var menuTitle: String {
        L10n.string("account.card.passkey.menu", table: .signIn)
    }

    public var body: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Image(systemName: "person.badge.key")
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.accentTextColor)
                .accessibilityHidden(true)
            Text(L10n.string("account.card.passkey.title", table: .signIn))
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryText)
                // Wraps rather than truncates: French and Spanish run past
                // one line on a phone and would cut off before "passkey".
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onAdd) {
                Text(L10n.string("account.card.passkey.add", table: .signIn))
                    .font(SessionsTypography.caption.weight(.bold))
                    .foregroundStyle(brand.accentTextColor)
                    .fixedSize()
                    // A caption line plus 14pt each way: 44pt to tap.
                    .contentShape(Rectangle().inset(by: -14))
            }
            .buttonStyle(.plain)
            // "Add" alone says nothing out of context.
            .accessibilityLabel(L10n.string("account.card.passkey.menu", table: .signIn))
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
        // A neutral inset on the plain card: the icon and Add carry the
        // accent, so the strip sits in the list instead of tinting it.
        .background(
            brand.surfacePrimaryText.opacity(0.05),
            in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
        )
        .padding(.top, SessionsSpacing.xs)
    }
}
