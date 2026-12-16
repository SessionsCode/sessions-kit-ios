import SwiftUI

// The one sign-in every app draws. Each app keeps its own model and auth client
// and hands these views its state, so the layout, copy, code entry and motion
// can't drift between Go, white label, Business, Kiosk and ScoreKeep. The
// Android twin is `SignIn.kt` in android-core; the web's is
// `AuthPage` + `AuthStepHeader` over `ConfirmationCodeField`.

extension BrandTheme {
    /// What a field or card sits on: a veil of the page's own ink, so it lifts
    /// off the page in either scheme and under any brand, and lets the wash
    /// show through. A surface token can't: which one is lighter varies.
    var signInControlFill: Color { surfacePrimaryText.opacity(0.06) }
}

// MARK: - The mark

/// The Sessions S: the app icon's three staggered lanes, from the same drawing
/// as the web's `SessionsAppMark`. Fills with
/// the foreground style. When it appears, the lanes fade and draw on along the
/// curve once, back lane first (`SessionsLaneReveal`); Reduce Motion draws them in
/// place.
public struct SessionsLanesMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealStart: Date?
    @State private var revealed: Bool

    private let size: CGFloat
    private let animated: Bool

    /// Whether a mark has drawn itself on since the app launched. The reveal
    /// is a greeting: it plays once, on the first screen that shows the mark,
    /// and every later one (the business picker after sign-in, the launch
    /// screen, a sheet) shows the S already drawn instead of replaying it.
    @MainActor private static var hasRevealed = false

    /// How long the mark waits, drawn empty, before its lanes start: long
    /// enough for a sheet or screen to finish arriving, so the reveal plays on
    /// a settled surface rather than racing (and stuttering against) the
    /// presentation.
    static let revealDelay: Duration = .milliseconds(380)

    /// The mark appears already drawn when the device is saving power or
    /// running hot: the reveal is a nicety, and a dropped-frame reveal reads
    /// worse than none.
    private static var prefersStill: Bool {
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }

    public init(size: CGFloat = 40, animated: Bool = true) {
        self.size = size
        self.animated = animated
        _revealed = State(initialValue: MainActor.assumeIsolated { Self.hasRevealed })
    }

    public var body: some View {
        Group {
            if animated, !reduceMotion, !revealed, !Self.prefersStill {
                TimelineView(.animation) { context in
                    let elapsed = revealStart.map { context.date.timeIntervalSince($0) } ?? 0
                    let spines = Self.spines
                    ZStack {
                        ForEach(spines.indices, id: \.self) { index in
                            let lane = SessionsLaneReveal.at(index: index, elapsed: elapsed, lanes: spines.count)
                            DrawnLaneShape(spine: spines[index], reach: lane.reach, weight: lane.weight)
                                .opacity(SessionsMarkArt.laneOpacity[index] * lane.opacity)
                        }
                    }
                }
            } else {
                ZStack {
                    ForEach(SessionsMarkArt.lanes.indices, id: \.self) { index in
                        LaneShape(points: SessionsMarkArt.lanes[index])
                            .opacity(SessionsMarkArt.laneOpacity[index])
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .task {
            guard animated, !reduceMotion, !revealed, !Self.prefersStill else { return }
            // Empty until the surface has arrived (the lanes start undrawn).
            try? await Task.sleep(for: Self.revealDelay)
            guard !Task.isCancelled else { return }
            Self.hasRevealed = true
            revealStart = .now
            let length = SessionsLaneReveal.length(lanes: Self.spines.count)
            try? await Task.sleep(for: .seconds(length))
            revealed = true
        }
        .accessibilityHidden(true)
    }

    private static let spines = SessionsMarkArt.laneSpines.map(SessionsLaneReveal.Spine.init)
}

/// One lane part-way through its reveal.
private struct DrawnLaneShape: Shape {
    let spine: SessionsLaneReveal.Spine
    let reach: Double
    let weight: Double

    func path(in rect: CGRect) -> Path {
        SessionsLaneReveal.path(spine, reach: reach, weight: weight, in: rect)
    }
}

/// One lane, drawn from its unit-square polygon.
private struct LaneShape: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}

/// Which Sessions app is on screen. Its mark leads its own sign-in, so Polls
/// signs in under the coral S and Business under its dark one; Go's mark is the
/// Sessions mark itself. Set once at an app's root with
/// `.environment(\.sessionsApp, .polls)`; ScoreKeep and white label keep the
/// Sessions mark.
public enum SessionsAppMarkKind: String, Sendable, Hashable, CaseIterable {
    case go, business, kiosk, polls
    /// Ink with amber lanes, as on the web.
    case `internal`
    /// Cue, the instructor's planner: a calm sage.
    case plans

    var markPalette: SessionsMarkPalette {
        switch self {
        case .go: SessionsMarkArt.go
        case .business: SessionsMarkArt.business
        case .kiosk: SessionsMarkArt.kiosk
        case .polls: SessionsMarkArt.polls
        case .internal: SessionsMarkArt.internal
        case .plans: SessionsMarkArt.plans
        }
    }

    /// The middle of the mark's field: what its shadow is tinted with.
    var markShade: Color { markPalette.fieldStops[1] }
}

extension BrandTheme {
    /// The theme a sign-in draws in: the app icon's accent and wash over this
    /// theme, so Polls signs in in coral. Go keeps the theme as it is.
    func signIn(for app: SessionsAppMarkKind, dark: Bool) -> BrandTheme {
        guard let accent = app.markPalette.signIn else { return self }
        return overriding([
            "--sessions-color-accent": accent.accent,
            "--sessions-color-accent-on": "#FFFFFF",
            "--sessions-color-accent-text": dark ? accent.accentTextDark : accent.accentText,
            "--sessions-brand-gradient-from": accent.washFrom,
            "--sessions-brand-gradient-to": accent.washTo,
        ])
    }
}

/// Puts a sign-in surface in its app's accent (`BrandTheme.signIn(for:dark:)`).
/// Only the theme moves: the colour scheme stays the window's.
private struct SignInAccentModifier: ViewModifier {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsApp) private var app
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.environment(\.brandTheme, brand.signIn(for: app, dark: colorScheme == .dark))
    }
}

extension View {
    /// Puts a whole sign-in flow in its app's accent, for steps drawn outside
    /// `SignInScaffold` (the kiosk's setup). The scaffold applies it itself.
    public func sessionsSignInAccent() -> some View {
        modifier(SignInAccentModifier())
    }
}

/// "Sign in with Sessions" on an app's signed-out welcome: the primary button
/// in the app's sign-in accent (the colour its sign-in sheet opens in),
/// with the Sessions S drawn in the button's own label
/// colour — never the full-colour violet tile, which fights any accent but Go's.
public struct SignInWithSessionsButton: View {
    private let title: String
    private let isLoading: Bool
    private let action: () -> Void

    public init(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                // Takes the label's colour from the button style.
                SessionsLanesMark(size: 22, animated: false)
                    .frame(width: 22, height: 22)
            }
        }
        .buttonStyle(.sessions(.primary, isLoading: isLoading))
        .sessionsSignInAccent()
    }
}

extension EnvironmentValues {
    /// The app on screen, whose mark its sign-in draws (`SessionsAppMarkKind`).
    @Entry public var sessionsApp: SessionsAppMarkKind = .go
}

/// A Sessions app's mark: its home-screen icon's art in a circle. With `.go`
/// (the default) it is the Sessions mark, the one people already know from
/// their home screen, and it names Sessions rather than the business whose
/// theme is on screen. Fixed in both schemes and under any brand.
public struct SessionsMarkTile: View {
    private let size: CGFloat
    private let app: SessionsAppMarkKind

    public init(size: CGFloat = 72, app: SessionsAppMarkKind = .go) {
        self.size = size
        self.app = app
    }

    public var body: some View {
        // Round wherever an app's mark stands for it (the web `SessionsMarkTile` too).
        SessionsMarkField(app: app, size: size, shape: Circle())
    }
}

/// A mark's art clipped to `shape`: a circle for `SessionsMarkTile`, the
/// home-screen squircle for `SessionsAppAbout`'s drawn icon.
struct SessionsMarkField<MarkShape: InsettableShape>: View {
    let app: SessionsAppMarkKind
    let size: CGFloat
    let shape: MarkShape
    var animated = true

    var body: some View {
        let palette = app.markPalette
        ZStack {
            LinearGradient(colors: palette.fieldStops, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [
                    palette.glowColor.opacity(palette.glowOpacity),
                    palette.glowColor.opacity(0),
                ],
                center: palette.glowCenter,
                startRadius: 0,
                endRadius: size * palette.glowRadius
            )
            SessionsLanesMark(size: size, animated: animated)
                .foregroundStyle(palette.lane)
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        // A near-black field (Business) gets a firmer edge to hold its outline on a dark page.
        .overlay { shape.strokeBorder(.white.opacity(palette.edge ? 0.22 : 0.14), lineWidth: 0.5) }
    }
}

// MARK: - Who is asking

/// Who the person is signing in to, drawn at the top of the first step.
public enum SignInIdentity: Sendable, Hashable {
    /// The app's own account sign-in: the app's mark alone (the Sessions mark
    /// in Go, ScoreKeep and white label; `EnvironmentValues.sessionsApp`).
    case sessions
    /// A Sessions account used with a business, as in its own app: the
    /// business's mark, large, with the Sessions badge tucked under its
    /// bottom-right corner — the web sheet's `AccountConnectionMark`.
    case business(name: String, iconURL: URL?)
}

private struct SignInIdentityMark: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsApp) private var app
    let identity: SignInIdentity

    var body: some View {
        switch identity {
        case .sessions:
            SessionsMarkTile(app: app)
                // Go keeps the theme's accent, as before; another app's mark casts its own colour.
                .shadow(color: (app == .go ? brand.accentColor : app.markShade).opacity(0.35), radius: 24, y: 10)
        case .business(let name, let iconURL):
            // The business leads; the Sessions badge is tucked under its
            // bottom-right corner, in the theme's own ink touched with the
            // business's accent, never Sessions' violet: the web's
            // `AccountConnectionMark`. A soft ring of the accent leaves the
            // badge every few seconds, the way a live link pings.
            Avatar(name: name, url: iconURL, size: 72, rounded: true, brandFill: true)
                .overlay {
                    // The avatar's own corner, so the hairline sits on its edge.
                    RoundedRectangle(cornerRadius: Avatar.roundedCornerRadius(size: 72, radii: brand.radii), style: .continuous)
                        .strokeBorder(brand.surfacePrimaryText.opacity(0.16), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.14), radius: 1, y: 1)
                .shadow(color: brand.accentColor.opacity(0.4), radius: 18, y: 10)
                .overlay(alignment: .bottomTrailing) {
                    SignInSessionsBadge(size: 30)
                        .offset(x: 8, y: 8)
                }
                .padding(.bottom, 6)
                .accessibilityHidden(true)
        }
    }
}

/// The Sessions S on a disc of the theme's own ink touched with the
/// business's accent, cut into the icon's corner by a ring of the surface.
/// The web's `.Badge` in `AccountConnectionMark`. `pings` is off where the
/// badge is small (an invite card's medallion), as the web's small mark is
/// still.
struct SignInSessionsBadge: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat
    var pings: Bool = true

    var body: some View {
        let tint = brand.accentColor
        SessionsLanesMark(size: size * 0.72, animated: false)
            .foregroundStyle(brand.surfacePrimaryText.mix(with: tint, by: 0.4))
            .frame(width: size, height: size)
            .background(Circle().fill(brand.surfacePrimaryBackground.mix(with: tint, by: 0.14)))
            .overlay(Circle().strokeBorder(tint.opacity(0.26), lineWidth: 1))
            .background {
                if pings && !reduceMotion {
                    SignInBadgePing(color: tint)
                }
            }
            .padding(3)
            .background(brand.surfacePrimaryBackground, in: Circle())
            .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
    }
}

/// A ring of the accent that leaves the badge and fades, every 2.8 seconds.
private struct SignInBadgePing: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let phase = time.truncatingRemainder(dividingBy: 2.8) / 2.8
            let progress = min(phase / 0.55, 1)
            // Ease out: fast away from the badge, slowing as it fades.
            let eased = 1 - pow(1 - progress, 3)
            Circle()
                .strokeBorder(color.opacity(0.55), lineWidth: 2)
                .scaleEffect(1 + 0.9 * eased)
                .opacity(0.9 * (1 - progress))
        }
    }
}

// MARK: - The backdrop

/// A slow wash of brand colour from the top of the screen — the native twin of
/// the web's `.Wash`. Two soft pools drift a few points; Reduce Motion holds
/// them still. A brand with a gradient paints its own two colours; a neutral
/// theme takes the app's accent and a neighbouring hue.
public struct SignInBackdrop: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var drifted = false

    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let strength = colorScheme == .dark ? 0.34 : 0.22
            ZStack {
                pool(primary, strength: strength, diameter: width * 1.5)
                    .offset(x: -width * 0.3 + (drifted ? 18 : -18), y: -width * 0.55)
                pool(secondary, strength: strength * 0.85, diameter: width * 1.3)
                    .offset(x: width * 0.38 + (drifted ? -14 : 14), y: -width * 0.5 + (drifted ? 12 : 0))
            }
            .frame(width: width, alignment: .top)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                drifted = true
            }
        }
    }

    private func pool(_ color: Color, strength: Double, diameter: CGFloat) -> some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [color.opacity(strength), color.opacity(strength * 0.35), color.opacity(0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
            .frame(width: diameter, height: diameter)
    }

    private var primary: Color {
        Color(hex: brand.brandGradientFromHex) ?? brand.accentColor
    }

    private var secondary: Color {
        Color(hex: brand.brandGradientToHex) ?? accentNeighbour
    }

    /// The accent walked a little around the wheel, so a one-colour theme's
    /// wash still has some depth.
    private var accentNeighbour: Color {
        let resolved = brand.accentColor.resolve(in: EnvironmentValues())
        return Self.rotated(resolved, degrees: 38)
    }

    private static func rotated(_ color: Color.Resolved, degrees: Double) -> Color {
        // Rodrigues' rotation about the grey axis: what CSS `hue-rotate` does.
        let radians = degrees * .pi / 180
        let cosine = Float(cos(radians))
        let sine = Float(sin(radians))
        let third: Float = 1 / 3
        let root: Float = 0.57735
        let a = cosine + (1 - cosine) * third
        let b = third * (1 - cosine) - root * sine
        let c = third * (1 - cosine) + root * sine
        return Color(
            red: Double(max(0, min(1, color.red * a + color.green * b + color.blue * c))),
            green: Double(max(0, min(1, color.red * c + color.green * a + color.blue * b))),
            blue: Double(max(0, min(1, color.red * b + color.green * c + color.blue * a)))
        )
    }
}

// MARK: - The layout

/// The page every sign-in step sits on: the wash, the mark, then the step,
/// capped to a readable column and scrolling out of the keyboard's way. It
/// fits a full-screen root (Business), a sheet (Go, ScoreKeep) and a Mac sheet.
public struct SignInScaffold<Content: View>: View {
    private let identity: SignInIdentity
    private let content: Content

    public init(identity: SignInIdentity = .sessions, @ViewBuilder content: () -> Content) {
        self.identity = identity
        self.content = content()
    }

    public var body: some View {
        // The app's accent goes on first, so the page below reads it.
        SignInScaffoldPage(identity: identity, content: content)
            .modifier(SignInAccentModifier())
    }
}

/// Set by a step that needs the room the identity mark takes: the sign-up
/// code step, whose passkey card would otherwise push the code boxes down to
/// the keyboard's edge. The card carries its own icon, so the mark isn't missed.
struct SignInHidesMarkKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

// MARK: - A sheet as tall as its step

extension EnvironmentValues {
    /// Set by `signInSheetSizing()`: where the page reports how tall it wants
    /// to be. Nil on a full-screen root, which fills the screen.
    @Entry var signInSheetHeight: Binding<CGFloat?>?
}

private struct SignInSheetSizing: ViewModifier {
    @State private var height: CGFloat?

    func body(content: Content) -> some View {
        content
            .environment(\.signInSheetHeight, $height)
            // Until the first step is measured, about the email step's height,
            // so the sheet doesn't rise to the top and then drop.
            .presentationDetents([.height(height ?? 520)])
            .presentationDragIndicator(.hidden)
    }
}

public extension View {
    /// Sizes the sheet a `SignInScaffold` sits in to the step it shows (and its
    /// navigation bar), the way a confirmation sheet hugs its buttons, rather
    /// than the whole screen with the step pinned under the bar. Goes on the
    /// sheet's root, outside its `NavigationStack`.
    func signInSheetSizing() -> some View {
        modifier(SignInSheetSizing())
    }
}

private struct SignInScaffoldPage<Content: View>: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.signInSheetHeight) private var sheetHeight
    @State private var hidesMark = false

    let identity: SignInIdentity
    let content: Content

    var body: some View {
        ScrollView {
            // Tight enough that a step's last link clears the keyboard in a sheet,
            // which has a navigation bar above it as well.
            VStack(spacing: SessionsSpacing.lg) {
                if !hidesMark {
                    SignInIdentityMark(identity: identity)
                        .padding(.top, SessionsSpacing.xs)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                // Stacked, so the leaving step and the arriving one overlap
                // rather than doubling the page's height (and a sized sheet's)
                // while they swap.
                ZStack(alignment: .top) { content }
            }
            .onPreferenceChange(SignInHidesMarkKey.self) { hides in
                hidesMark = hides
            }
            .animation(
                SessionsMotion.animation(.spring(response: 0.42, dampingFraction: 0.86), reduceMotion: reduceMotion),
                value: hidesMark
            )
            .padding(.horizontal, SessionsSpacing.xl)
            .padding(.bottom, SessionsSpacing.xl)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        // A full-screen sign-in (Business, the kiosk) sits in the middle of
        // the screen rather than pinned under the status bar with the lower
        // half empty; a sized sheet is already exactly as tall as the step.
        .defaultScrollAnchor(sheetHeight == nil ? .center : .top, for: .alignment)
        // In a sized sheet: the step plus the navigation bar above it. The
        // bottom inset is left out, since it grows with the keyboard.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            (geometry.contentSize.height + geometry.contentInsets.top).rounded()
        } action: { _, height in
            guard let sheetHeight, height > 0, sheetHeight.wrappedValue != height else { return }
            sheetHeight.wrappedValue = height
        }
        .background { SignInBackdrop().ignoresSafeArea() }
        .background(brand.surfacePrimaryBackground.ignoresSafeArea())
    }
}

/// A step's title and the line under it.
public struct SignInHeading: View {
    @Environment(\.brandTheme) private var brand
    private let title: String
    private let message: Text?

    public init(title: String, message: String?) {
        self.title = title
        self.message = message.map { Text($0) }
    }

    public init(title: String, message: Text) {
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: SessionsSpacing.sm) {
            Text(title)
                .font(SessionsTypography.signInTitle)
                .foregroundStyle(brand.surfacePrimaryText)
                .accessibilityAddTraits(.isHeader)
            if let message {
                message
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The email field: tall, one icon, and the brand's ring while it has focus.
private struct SignInEmailField: View {
    @Environment(\.brandTheme) private var brand
    @FocusState private var focused: Bool

    @Binding var text: String
    let isInvalid: Bool
    let autoFocus: Bool
    /// Each change moves focus here (the failure callout's "Use email").
    var focusRequest: Int = 0
    let onSubmit: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: "envelope")
                .foregroundStyle(focused ? brand.accentTextColor : brand.surfacePrimaryTextSubdued)
                .accessibilityHidden(true)
            TextField(
                L10n.string("signIn.email.label", table: .signIn),
                text: $text,
                prompt: Text(L10n.string("signIn.email.placeholder", table: .signIn))
            )
            .labelsHidden()
            .font(SessionsTypography.rowTitle)
            .foregroundStyle(brand.surfacePrimaryText)
            .textFieldStyle(.plain)
            .focused($focused)
            // `.username`, not `.emailAddress`: it is what tells iOS this is
            // an account field, so the QuickType bar offers this site's
            // passkeys while an autofill-assisted passkey request is armed.
            .textContentType(.username)
            #if os(iOS)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
            .submitLabel(.send)
            .onSubmit(onSubmit)
            .accessibilityLabel(L10n.string("signIn.email.label", table: .signIn))
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(minHeight: 56)
        .background(brand.signInControlFill, in: shape)
        .overlay {
            shape.strokeBorder(
                isInvalid ? Color.sessionsCriticalText : focused ? brand.accentTextColor : brand.surfacePrimaryBorder.opacity(0.8),
                lineWidth: focused || isInvalid ? 1.5 : 1
            )
        }
        .shadow(color: focused ? brand.accentColor.opacity(0.18) : .clear, radius: 10)
        .contentShape(shape)
        .onTapGesture { focused = true }
        .sessionsAnimation(value: focused)
        .task {
            guard autoFocus else { return }
            try? await Task.sleep(for: .milliseconds(280))
            focused = true
        }
        .onChange(of: focusRequest) { focused = true }
    }
}

// MARK: - The steps

/// Copy a model needs for what these views draw.
public enum SignInCopy {
    /// An address that can't be one, said when Send code is tapped.
    public static var invalidEmail: String { L10n.string("signIn.error.email", table: .signIn) }
    /// A passkey ceremony that failed (not one the person dismissed): the
    /// callout's body, the same words the web uses.
    public static var passkeyFailed: String { L10n.string("signIn.error.passkeyFailed", table: .signIn) }
    /// The passkey sheet closed without a passkey: the callout's body.
    public static var noPasskey: String { L10n.string("signIn.error.noPasskey", table: .signIn) }
    /// A name is needed to create an account.
    public static var nameRequired: String { L10n.string("signIn.error.name", table: .signIn) }
    /// The offer's passkey (after a code sign-in) couldn't be made.
    public static var passkeyCreateFailed: String { L10n.string("signIn.createPasskey.failed", table: .signIn) }
    /// The code step's sign-up passkey couldn't be made: the callout's body,
    /// which says the code still works.
    public static var signUpPasskeyFailed: String { L10n.string("signIn.createPasskey.failedBody", table: .signIn) }
}

/// A sign-in failure as the callout under its control shows it. Every value
/// is new — even the same failure twice — so the step reacts again (shake,
/// haptic, announcement) on a repeat.
public struct SignInProblem: Equatable, Identifiable, Sendable {
    public enum Kind: Sendable, Equatable {
        /// The passkey sheet closed without one.
        case passkeyNone
        /// A passkey was chosen but the ceremony or the server refused it.
        case passkeyFailed
        /// The passkey offered on a sign-up's code step couldn't be saved.
        case passkeyCreateFailed
    }

    public let id: UUID
    public let kind: Kind
    /// What happened beyond the title, and what to do next.
    public let message: String

    /// - Parameter message: The server's own words, when it said something;
    ///   otherwise the shared body for `kind`.
    public init(_ kind: Kind, message: String? = nil) {
        self.id = UUID()
        self.kind = kind
        self.message = message.flatMap { $0.isEmpty ? nil : $0 } ?? {
            switch kind {
            case .passkeyNone: SignInCopy.noPasskey
            case .passkeyFailed: SignInCopy.passkeyFailed
            case .passkeyCreateFailed: SignInCopy.signUpPasskeyFailed
            }
        }()
    }

    var title: String {
        switch kind {
        case .passkeyNone: L10n.string("signIn.problem.passkeyNone.title", table: .signIn)
        case .passkeyFailed: L10n.string("signIn.problem.passkeyFailed.title", table: .signIn)
        case .passkeyCreateFailed: L10n.string("signIn.problem.passkeyCreateFailed.title", table: .signIn)
        }
    }
}

/// The first step: who you are. Its title and line are the app's own; the rest
/// is the same everywhere. A passkey is offered only by an app that can run the
/// ceremony (ScoreKeep and the kiosk don't); where it is, it leads and carries
/// the fill, and the emailed code follows as the outlined second way in — the
/// order the web's sign-in page and sheet draw too. Spacing alone sets the two
/// apart. With no passkey the code is the only way in, so it takes the fill.
public struct SignInEmailStep: View {
    @Binding private var email: String
    private let title: String
    private let message: String?
    private let error: String?
    private let isBusy: Bool
    private let onSend: () -> Void
    private let onPasskey: (() -> Void)?
    private let isPasskeyBusy: Bool
    private let passkeyProblem: SignInProblem?
    private let onDismissProblem: () -> Void
    private let onCreateAccount: (() -> Void)?
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts shakes; the passkey button's offset is a function of it.
    @State private var shakes: CGFloat = 0
    /// Bumped to move focus to the email field from the callout.
    @State private var emailFocusRequest = 0
    /// VoiceOver focus returns here when the callout is dismissed or retried.
    @AccessibilityFocusState private var passkeyFocused: Bool

    /// - Parameter title: Nil says "Sign in to Sessions".
    /// - Parameter isPasskeyBusy: The passkey ceremony is what's running: its
    ///   button spins, and Send code only waits.
    /// - Parameter passkeyProblem: Why the passkey didn't sign in, drawn as a
    ///   titled callout under the passkey button with the next steps.
    /// - Parameter onDismissProblem: The callout's ×.
    /// - Parameter onCreateAccount: Offers "Create an account" under the
    ///   form, for an app that can sign people up. Nil leaves it out.
    public init(
        title: String? = nil,
        message: String?,
        email: Binding<String>,
        error: String?,
        isBusy: Bool,
        onSend: @escaping () -> Void,
        onPasskey: (() -> Void)? = nil,
        isPasskeyBusy: Bool = false,
        passkeyProblem: SignInProblem? = nil,
        onDismissProblem: @escaping () -> Void = {},
        onCreateAccount: (() -> Void)? = nil
    ) {
        self.title = title ?? L10n.string("signIn.title", table: .signIn)
        self.message = message
        self._email = email
        self.error = error
        self.isBusy = isBusy
        self.onSend = onSend
        self.onPasskey = onPasskey
        self.isPasskeyBusy = isPasskeyBusy
        self.passkeyProblem = passkeyProblem
        self.onDismissProblem = onDismissProblem
        self.onCreateAccount = onCreateAccount
    }

    public var body: some View {
        VStack(spacing: SessionsSpacing.xl) {
            SignInHeading(title: title, message: message)
            if let onPasskey {
                VStack(spacing: SessionsSpacing.sm) {
                    Button(action: onPasskey) {
                        Label(L10n.string("signIn.usePasskey", table: .signIn), systemImage: "touchid")
                    }
                    .buttonStyle(SessionsButtonStyle(.primary, isLoading: isPasskeyBusy))
                    .disabled(isBusy)
                    .accessibilityFocused($passkeyFocused)
                    // One damped shake per new failure — "that was me".
                    .modifier(SignInShake(progress: shakes))
                    // Why the passkey didn't sign in, under the button that
                    // raised it, titled, with the next step one tap away.
                    if let passkeyProblem {
                        SignInProblemCallout(
                            problem: passkeyProblem,
                            actions: problemActions(onPasskey: onPasskey),
                            onDismiss: {
                                onDismissProblem()
                                passkeyFocused = true
                            }
                        )
                        .id(passkeyProblem.id)
                        .transition(reduceMotion ? .signInProblemReduced : .signInProblem)
                    }
                }
                .sensoryFeedback(.error, trigger: passkeyProblem?.id) { _, new in new != nil }
                .onChange(of: passkeyProblem?.id) { _, new in
                    guard new != nil, let passkeyProblem else { return }
                    // Once per failure, here rather than in the callout's
                    // onAppear, which would replay it when the view returns.
                    AccessibilityNotification.Announcement("\(passkeyProblem.title). \(passkeyProblem.message)").post()
                    guard !reduceMotion else { return }
                    withAnimation(.linear(duration: 0.42)) { shakes += 1 }
                }
            }
            VStack(spacing: SessionsSpacing.sm) {
                VStack(spacing: 0) {
                    SignInEmailField(
                        text: $email,
                        isInvalid: error != nil,
                        autoFocus: onPasskey == nil,
                        focusRequest: emailFocusRequest,
                        onSubmit: onSend
                    )
                    SignInErrorLine(error)
                }
                // Stays live with an empty field: a greyed button reads as
                // broken, and the model says what's wrong with the address.
                Button(action: onSend) {
                    Text(L10n.string("signIn.sendCode", table: .signIn))
                }
                .buttonStyle(SessionsButtonStyle(onPasskey == nil ? .primary : .secondary, isLoading: isBusy && !isPasskeyBusy))
                .disabled(isBusy)
            }
            // A new address gets no code from "Send code" (the server won't
            // say which addresses have accounts), so creating one is its own,
            // named way in.
            if let onCreateAccount {
                Button(L10n.string("signIn.createAccount.link", table: .signIn), action: onCreateAccount)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .disabled(isBusy)
                    // Its 44pt target already gives it room: close under the
                    // form, as "Sign in instead" sits under Create account.
                    .padding(.top, -SessionsSpacing.md)
            }
        }
        // The callout opening pushes the email pair down on the same spring,
        // rather than the pair jumping and the card fading in after.
        .animation(
            SessionsMotion.animation(.spring(response: 0.42, dampingFraction: 0.82), reduceMotion: reduceMotion),
            value: passkeyProblem?.id
        )
    }

    /// Try the passkey again, and the emailed code: sent at once when an
    /// address is typed, otherwise the field takes focus.
    private func problemActions(onPasskey: @escaping () -> Void) -> [SignInProblemCallout.Action] {
        let typed = email.trimmingCharacters(in: .whitespaces)
        let looksLikeEmail = typed.contains("@") && typed.split(separator: "@").last?.contains(".") == true
        return [
            .init(title: L10n.string("signIn.problem.tryAgain", table: .signIn)) {
                passkeyFocused = true
                onPasskey()
            },
            looksLikeEmail
                ? .init(title: L10n.string("signIn.problem.sendCode", table: .signIn), perform: onSend)
                : .init(title: L10n.string("signIn.problem.useEmail", table: .signIn)) {
                    onDismissProblem()
                    emailFocusRequest += 1
                },
        ]
    }
}

/// A sign-in failure under the control that raised it: a titled, tinted card
/// with what to do next and a dismiss. The icon settles in a beat after the
/// card with a small overshoot; VoiceOver hears the title and body at once.
struct SignInProblemCallout: View {
    struct Action: Identifiable {
        let title: String
        let perform: () -> Void
        var id: String { title }
    }

    let problem: SignInProblem
    let actions: [Action]
    let onDismiss: () -> Void

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var iconSettled = false

    private var tone: Color { brand.criticalColor }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            Image(systemName: "exclamationmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tone)
                .frame(width: 28, height: 28)
                .background(tone.opacity(0.16), in: Circle())
                .scaleEffect(iconSettled || reduceMotion ? 1 : 0.5)
                .rotationEffect(.degrees(iconSettled || reduceMotion ? 0 : -12))
                .opacity(iconSettled ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(problem.title)
                    .font(SessionsTypography.rowTitleStrong)
                Text(problem.message)
                    .font(SessionsTypography.rowSubtitle)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: SessionsSpacing.lg) {
                    ForEach(actions) { action in
                        Button(action: action.perform) {
                            Text(action.title)
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .underline()
                                // A comfortable 44pt tap target around compact text.
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, -SessionsSpacing.sm)
                .padding(.bottom, -SessionsSpacing.md)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(0.75)
            // The 44pt target sits over the card's corner, not inside it.
            .padding(.top, -SessionsSpacing.sm)
            .accessibilityLabel(L10n.string("signIn.problem.dismiss", table: .signIn))
        }
        .foregroundStyle(tone)
        .padding(.leading, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.md)
        .background(tone.opacity(0.09), in: shape)
        .overlay { shape.strokeBorder(tone.opacity(0.28), lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .onAppear {
            withAnimation(SessionsMotion.animation(.spring(response: 0.42, dampingFraction: 0.55).delay(0.06), reduceMotion: reduceMotion)) {
                iconSettled = true
            }
        }
    }
}

/// A damped side-to-side shake. `progress` counts shakes: each whole step
/// is one shake, and the view rests at every integer.
private struct SignInShake: GeometryEffect {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let t = progress - progress.rounded(.down)
        let x = 7 * sin(t * .pi * 6) * (1 - t)
        return ProjectionTransform(CGAffineTransform(translationX: x, y: 0))
    }
}

extension AnyTransition {
    /// A failure callout arriving under its control: the email pair below
    /// makes room first, then the card fades in as it settles a few points
    /// down from the top — so it never draws over a field still moving out
    /// of its way. It leaves by fading quickly as it shrinks toward the
    /// control it belongs to, before the pair below closes the gap.
    static var signInProblem: AnyTransition {
        .asymmetric(
            insertion: .opacity
                .animation(.easeOut(duration: 0.22).delay(0.16))
                .combined(with: .scale(scale: 0.97, anchor: .top))
                .combined(with: .offset(y: -6)),
            removal: .opacity
                .animation(.easeIn(duration: 0.12))
                .combined(with: .scale(scale: 0.97, anchor: .top))
        )
    }

    /// ``signInProblem`` under Reduce Motion: the same fades, with no scale
    /// or slide — as on web and Android.
    static var signInProblemReduced: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.16)),
            removal: .opacity.animation(.easeIn(duration: 0.12))
        )
    }
}

/// The second step: the six boxes. The code submits itself when the last digit
/// lands, so the button is the VoiceOver path and the retry — except while a
/// sign-up's passkey is still on offer (`holdsCompleteCode`): then a full code
/// waits for "Create", and the boxes let go of focus so the keyboard drops and
/// the card and the button are in reach.
public struct SignInCodeStep: View {
    @Environment(\.brandTheme) private var brand
    @Binding private var code: String
    private let email: String
    private let error: String?
    private let isBusy: Bool
    private let onVerify: () -> Void
    private let onResend: () -> Void
    private let onChangeEmail: () -> Void
    private let signUpPasskey: SignInSignUpPasskey?
    private let creatingAccount: Bool
    private let holdsCompleteCode: Bool

    /// When the resend link wakes up again, so it can't be hammered.
    @State private var resendAvailableAt = Date.now.addingTimeInterval(Self.resendCooldown)

    /// The same wait as the web's (`SIGN_IN_RESEND_COOLDOWN_SECONDS`).
    private static let resendCooldown: TimeInterval = 30

    public init(
        email: String,
        code: Binding<String>,
        error: String?,
        isBusy: Bool,
        onVerify: @escaping () -> Void,
        onResend: @escaping () -> Void,
        onChangeEmail: @escaping () -> Void,
        signUpPasskey: SignInSignUpPasskey? = nil,
        creatingAccount: Bool = false,
        holdsCompleteCode: Bool = false
    ) {
        self.signUpPasskey = signUpPasskey
        self.creatingAccount = creatingAccount
        self.holdsCompleteCode = holdsCompleteCode
        self.email = email
        self._code = code
        self.error = error
        self.isBusy = isBusy
        self.onVerify = onVerify
        self.onResend = onResend
        self.onChangeEmail = onChangeEmail
    }

    public var body: some View {
        VStack(spacing: SessionsSpacing.lg) {
            SignInHeading(
                title: L10n.string("signIn.code.title", table: .signIn),
                message: sentTo
            )
            .padding(.bottom, SessionsSpacing.xs)
            VStack(spacing: 0) {
                SessionsCodeField(
                    text: $code,
                    isError: error != nil,
                    isDisabled: isBusy,
                    submitsWhenComplete: !holdsCompleteCode,
                    onComplete: onVerify
                )
                SignInErrorLine(error)
            }
            // A sign-up's passkey, between the code and "Create": part of the
            // step that button finishes, never a second primary beside it.
            // Made, it turns to "Passkey saved", and this code is what makes
            // it the account's.
            if let signUpPasskey {
                SignInSignUpPasskeyCard(signUpPasskey)
            }
            Button(action: onVerify) {
                Text(L10n.string(creatingAccount ? "signIn.verify.createAccount" : "signIn.verify", table: .signIn))
            }
            .buttonStyle(SessionsButtonStyle(.primary, isLoading: isBusy))
            // Nothing to check until the code is whole; it then submits itself.
            .disabled(isBusy || code.count < 6)
            pasteAndResend
            Button(L10n.string("signIn.changeEmail", table: .signIn), action: onChangeEmail)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.accentTextColor)
                .buttonStyle(.plain)
                .disabled(isBusy)
        }
        // The card needs the mark's room while it's offered, so the step
        // (and "Create" under the card) fits the sheet; once it turns to
        // "Passkey saved", the mark comes back.
        .preference(key: SignInHidesMarkKey.self, value: signUpPasskey.map { !$0.isSaved } ?? false)
    }

    /// The address on its own weight, since a typo is what they're checking.
    private var sentTo: Text {
        let template = L10n.string("signIn.code.sentTo", table: .signIn)
        let parts = template.components(separatedBy: "%@")
        guard parts.count == 2 else { return Text(template) }
        return Text("\(parts[0])\(Text(email).fontWeight(.semibold).foregroundStyle(brand.surfacePrimaryText))\(parts[1])")
    }

    @ViewBuilder
    private var pasteAndResend: some View {
        HStack(spacing: SessionsSpacing.lg) {
            // The system's own paste control: it needs no clipboard prompt, and
            // it says out loud what the long press on the boxes only allows.
            if code.isEmpty {
                PasteButton(payloadType: String.self) { strings in
                    guard let pasted = strings.first else { return }
                    let digits = SessionsCodeField.digits(in: pasted, limit: 6)
                    guard !digits.isEmpty else { return }
                    code = digits
                    if digits.count == 6 && !holdsCompleteCode { onVerify() }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(brand.accentTextColor)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = Int(resendAvailableAt.timeIntervalSince(context.date).rounded(.up))
                if remaining > 0 {
                    // Words, not a disabled button, which would dim below the
                    // subdued text's contrast.
                    Text(L10n.format("signIn.resendIn", table: .signIn, remaining))
                        .monospacedDigit()
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                } else {
                    Button(L10n.string("signIn.resend", table: .signIn)) {
                        resendAvailableAt = Date.now.addingTimeInterval(Self.resendCooldown)
                        onResend()
                    }
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.accentTextColor)
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
            }
        }
        .sessionsAnimation(value: code.isEmpty)
    }
}

// MARK: - Creating an account

/// "Create an account": name and email, then a code to confirm the address.
/// The app's other half of the email step, for an address with no account —
/// "Send code" sends nothing to one (the server won't say which addresses
/// have accounts).
public struct SignInCreateAccountStep: View {
    @Environment(\.brandTheme) private var brand
    private let message: String?
    @Binding private var name: String
    @Binding private var email: String
    private let error: String?
    private let nameError: String?
    private let isBusy: Bool
    private let onCreate: () -> Void
    private let onSignIn: () -> Void
    /// Each change moves focus to the email field: the name's "next" key.
    @State private var emailFocusRequest = 0

    /// - Parameter message: The line under the title, when the sheet was
    ///   raised for something ("Create a Sessions account to continue with
    ///   Harbour Yoga."); nil for the standard "We'll email you a code".
    public init(
        message: String? = nil,
        name: Binding<String>,
        email: Binding<String>,
        error: String?,
        nameError: String? = nil,
        isBusy: Bool,
        onCreate: @escaping () -> Void,
        onSignIn: @escaping () -> Void
    ) {
        self.message = message
        self._name = name
        self._email = email
        self.error = error
        self.nameError = nameError
        self.isBusy = isBusy
        self.onCreate = onCreate
        self.onSignIn = onSignIn
    }

    public var body: some View {
        // One form: the two fields close together, the button a step below
        // them, and "Sign in instead" just under it (its 44pt target already
        // gives it room) — not three blocks spread down the sheet.
        VStack(spacing: SessionsSpacing.xl) {
            SignInHeading(
                title: L10n.string("signIn.createAccount.title", table: .signIn),
                message: message ?? L10n.string("signIn.createAccount.message", table: .signIn)
            )
            VStack(spacing: SessionsSpacing.md) {
                VStack(spacing: SessionsSpacing.sm) {
                    VStack(spacing: 0) {
                        // The name's key says "next", so it goes on to the email
                        // rather than submitting a half-filled form.
                        SignInNameField(text: $name, isInvalid: nameError != nil, onSubmit: { emailFocusRequest += 1 })
                        SignInErrorLine(nameError)
                    }
                    VStack(spacing: 0) {
                        SignInEmailField(
                            text: $email,
                            isInvalid: error != nil,
                            autoFocus: false,
                            focusRequest: emailFocusRequest,
                            onSubmit: onCreate
                        )
                        SignInErrorLine(error)
                    }
                }
                Button(action: onCreate) {
                    Text(L10n.string("signIn.createAccount.button", table: .signIn))
                }
                .buttonStyle(SessionsButtonStyle(.primary, isLoading: isBusy))
                .disabled(isBusy)
                Button(L10n.string("signIn.createAccount.signInLink", table: .signIn), action: onSignIn)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .disabled(isBusy)
            }
        }
    }
}

/// The name field, drawn like the email field beside it.
private struct SignInNameField: View {
    @Environment(\.brandTheme) private var brand
    @FocusState private var focused: Bool
    @Binding var text: String
    let isInvalid: Bool
    let onSubmit: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
        HStack(spacing: SessionsSpacing.md) {
            Image(systemName: "person")
                .foregroundStyle(focused ? brand.accentTextColor : brand.surfacePrimaryTextSubdued)
                .accessibilityHidden(true)
            TextField(
                L10n.string("signIn.createAccount.nameLabel", table: .signIn),
                text: $text,
                prompt: Text(L10n.string("signIn.createAccount.namePlaceholder", table: .signIn))
            )
            .labelsHidden()
            .font(SessionsTypography.rowTitle)
            .foregroundStyle(brand.surfacePrimaryText)
            .textFieldStyle(.plain)
            .focused($focused)
            .textContentType(.name)
            #if os(iOS)
            .textInputAutocapitalization(.words)
            #endif
            .submitLabel(.next)
            .onSubmit(onSubmit)
            .accessibilityLabel(L10n.string("signIn.createAccount.nameLabel", table: .signIn))
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(minHeight: 56)
        .background(brand.signInControlFill, in: shape)
        .overlay {
            shape.strokeBorder(
                isInvalid ? Color.sessionsCriticalText : focused ? brand.accentTextColor : brand.surfacePrimaryBorder.opacity(0.8),
                lineWidth: focused || isInvalid ? 1.5 : 1
            )
        }
        .contentShape(shape)
        .onTapGesture { focused = true }
        .sessionsAnimation(value: focused)
        .task {
            try? await Task.sleep(for: .milliseconds(280))
            focused = true
        }
    }
}

/// The passkey a sign-up's code step offers, and what became of it.
public struct SignInSignUpPasskey {
    public var isSaved: Bool
    public var isBusy: Bool
    public var problem: SignInProblem?
    public var onCreate: () -> Void
    public var onDismissProblem: () -> Void

    public init(
        isSaved: Bool,
        isBusy: Bool,
        problem: SignInProblem?,
        onCreate: @escaping () -> Void,
        onDismissProblem: @escaping () -> Void
    ) {
        self.isSaved = isSaved
        self.isBusy = isBusy
        self.problem = problem
        self.onCreate = onCreate
        self.onDismissProblem = onDismissProblem
    }
}

/// The passkey, offered on a sign-up's code step between the boxes and
/// "Create". The code is always what confirms the address and "Create" is the
/// step's one primary; the passkey is part of what it finishes, to take while
/// the code travels so there is never a code to wait for again. It belongs to
/// nobody until the code is entered — the code attaches it
/// (`server/passkeys/sign-up.ts`). There is no skip: entering the code
/// without one simply creates the account. While it is on offer the code
/// waits for "Create" rather than submitting itself.
///
/// The offer is a `SessionsInviteCard`, the same card as the account a guest
/// is offered on a confirmation: the whole card is the call to action, with a
/// wide strip along its foot rather than a second filled button. Made, the
/// card turns to "Passkey saved". A failure takes the card's place as the
/// sign-in screen's titled callout, with a try-again and a dismiss that
/// brings the offer back. The web's sign-in sheet and sign-up page
/// (`PasskeyCard` with `emphasis="subdued"`), and Android, draw the same card.
struct SignInSignUpPasskeyCard: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let passkey: SignInSignUpPasskey

    init(_ passkey: SignInSignUpPasskey) {
        self.passkey = passkey
    }

    var body: some View {
        VStack(spacing: 0) {
            if passkey.isSaved {
                SessionsInviteCardFace(
                    heading: L10n.string("signIn.createPasskey.savedTitle", table: .signIn),
                    description: L10n.string("signIn.createPasskey.savedDescription", table: .signIn),
                    surface: brand.surfacePrimaryBackground
                ) {
                    medallion(systemImage: "checkmark", tone: brand.positiveColor)
                }
                .transition(.opacity)
            } else if let problem = passkey.problem {
                SignInProblemCallout(
                    problem: problem,
                    actions: [
                        .init(title: L10n.string("signIn.problem.tryAgain", table: .signIn), perform: passkey.onCreate),
                    ],
                    onDismiss: passkey.onDismissProblem
                )
                .id(problem.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            } else {
                offer
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(
            SessionsMotion.animation(.spring(response: 0.42, dampingFraction: 0.82), reduceMotion: reduceMotion),
            value: passkey.isSaved
        )
        .animation(
            SessionsMotion.animation(.spring(response: 0.36, dampingFraction: 0.86), reduceMotion: reduceMotion),
            value: passkey.problem?.id
        )
        .sensoryFeedback(.error, trigger: passkey.problem?.id) { _, new in new != nil }
        .onChange(of: passkey.problem?.id) { _, new in
            guard new != nil, let problem = passkey.problem else { return }
            AccessibilityNotification.Announcement("\(problem.title). \(problem.message)").post()
        }
        .onChange(of: passkey.isSaved) { _, saved in
            guard saved else { return }
            AccessibilityNotification.Announcement(
                "\(L10n.string("signIn.createPasskey.savedTitle", table: .signIn)). \(L10n.string("signIn.createPasskey.savedDescription", table: .signIn))"
            ).post()
        }
    }

    private var offer: some View {
        SessionsInviteCard(
            heading: L10n.string("signIn.createPasskey.title", table: .signIn),
            description: L10n.string("signIn.createPasskey.description", table: .signIn),
            actionLabel: L10n.string("signIn.createPasskey.button", table: .signIn),
            actionSystemImage: "touchid",
            isBusy: passkey.isBusy,
            surface: brand.surfacePrimaryBackground,
            action: passkey.onCreate
        ) {
            medallion(systemImage: "person.badge.key.fill", tone: brand.accentColor)
        }
    }

    /// The card's round mark: the key on the accent, or the check on the
    /// positive tone once it is made.
    private func medallion(systemImage: String, tone: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tone.mix(with: brand.surfacePrimaryText, by: 0.3))
            .frame(width: 40, height: 40)
            .background(tone.opacity(0.14), in: brand.radii.roundShape)
            .overlay(brand.radii.roundShape.strokeBorder(tone.opacity(0.26), lineWidth: 1))
    }
}

/// Signed in with a code because the account has no passkey: one offer to
/// add one, holding the hand-off. "Continue" is the expected answer, so it is
/// the quieter twin rather than a link; a "no" is remembered for a while by the
/// model, so it doesn't come back on every code.
public struct SignInOfferPasskeyStep: View {
    private let error: String?
    private let isBusy: Bool
    private let onAdd: () -> Void
    private let onContinue: () -> Void

    public init(
        error: String?,
        isBusy: Bool,
        onAdd: @escaping () -> Void,
        onContinue: @escaping () -> Void
    ) {
        self.error = error
        self.isBusy = isBusy
        self.onAdd = onAdd
        self.onContinue = onContinue
    }

    public var body: some View {
        VStack(spacing: SessionsSpacing.xl) {
            SignInHeading(
                title: L10n.string("signIn.offerPasskey.title", table: .signIn),
                message: L10n.string("signIn.offerPasskey.message", table: .signIn)
            )
            VStack(spacing: SessionsSpacing.sm) {
                SignInErrorLine(error)
                Button(action: onAdd) {
                    Label(L10n.string("signIn.offerPasskey.button", table: .signIn), systemImage: "touchid")
                }
                .buttonStyle(SessionsButtonStyle(.primary, isLoading: isBusy))
                .disabled(isBusy)
                Button(action: onContinue) {
                    Text(L10n.string("signIn.offerPasskey.continue", table: .signIn))
                }
                .buttonStyle(SessionsButtonStyle(.secondary))
                .disabled(isBusy)
            }
        }
    }
}

/// Where a "not now" to the after-sign-in passkey offer is remembered, and for
/// how long it holds: the web's 30 days, on this device.
public enum SignInPasskeyOffer {
    private static let key = "sessions.passkeyOfferDeclinedAt"
    private static let quiet: TimeInterval = 30 * 24 * 60 * 60

    public static var declinedRecently: Bool {
        let at = UserDefaults.standard.double(forKey: key)
        return at > 0 && Date.now.timeIntervalSince1970 - at < quiet
    }

    public static func rememberDeclined() {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: key)
    }
}

/// An error line that folds its own gap in and out.
private struct SignInErrorLine: View {
    private let error: String?

    init(_ error: String?) {
        self.error = error
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Its own gap above, only while it shows: with no error the line
            // takes no room, rather than doubling the gap between the field
            // above it and what follows.
            if let error { SessionsInlineError(error).padding(.top, SessionsSpacing.xs) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsAnimation(value: error)
        // The refusal empties the boxes and keeps focus on them, so VoiceOver
        // has nothing to say unless it's told.
        .onChange(of: error) { _, message in
            guard let message else { return }
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

// MARK: - The picker

/// A business on the picker. `theme` is the business's own brand, so its
/// default mark is painted in its colours rather than the current theme's —
/// the web's `BusinessAvatar`. Nil falls back to the ambient theme.
public struct SignInBusinessChoice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let handle: String?
    public let iconURL: URL?
    public let thumbHash: String?
    public let theme: BrandTheme?
    /// A short tag beside the name ("Sample" for a sample business), worded
    /// by the app; nil for none.
    public let tag: String?

    public init(
        id: String,
        name: String,
        handle: String?,
        iconURL: URL? = nil,
        thumbHash: String? = nil,
        theme: BrandTheme? = nil,
        tag: String? = nil
    ) {
        self.id = id
        self.name = name
        self.handle = handle
        self.iconURL = iconURL
        self.thumbHash = thumbHash
        self.theme = theme
        self.tag = tag
    }
}

/// "Which business?", shown after signing in with more than one. Sits on the
/// same page as the sign-in it follows: the wash, a heading, then a card of
/// rows that settle in one after another. A long list gets a search field.
public struct SessionsBusinessPicker<Footer: View>: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let title: String
    private let message: String?
    private let businesses: [SignInBusinessChoice]
    private let busyId: String?
    private let onSelect: (SignInBusinessChoice) -> Void
    private let footer: Footer

    @State private var query = ""
    @State private var settled = false

    /// More than a phone screen of rows is where a search starts to earn its
    /// place above them.
    private static var searchThreshold: Int { 7 }

    /// - Parameter busyId: The row that was chosen and is now opening.
    public init(
        title: String? = nil,
        message: String?,
        businesses: [SignInBusinessChoice],
        busyId: String? = nil,
        onSelect: @escaping (SignInBusinessChoice) -> Void,
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.title = title ?? L10n.string("picker.title", table: .signIn)
        self.message = message
        self.businesses = businesses
        self.busyId = busyId
        self.onSelect = onSelect
        self.footer = footer()
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: SessionsSpacing.xl) {
                SignInIdentityMark(identity: .sessions)
                    .padding(.top, SessionsSpacing.xl)
                SignInHeading(title: title, message: message)
                if businesses.count >= Self.searchThreshold {
                    searchField
                }
                if filtered.isEmpty {
                    Text(L10n.string("picker.noMatches", table: .signIn))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, SessionsSpacing.xl)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, business in
                            row(business, index: index)
                            if index < filtered.count - 1 {
                                Divider().padding(.leading, SessionsSpacing.lg + 52 + SessionsSpacing.md)
                            }
                        }
                    }
                    .background(brand.signInControlFill, in: cardShape)
                    .overlay { cardShape.strokeBorder(brand.surfacePrimaryBorder.opacity(0.6), lineWidth: 0.5) }
                    .clipShape(cardShape)
                }
                footer
            }
            .padding(.horizontal, SessionsSpacing.xl)
            .padding(.bottom, SessionsSpacing.xl)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { SignInBackdrop().ignoresSafeArea() }
        .background(brand.surfacePrimaryBackground.ignoresSafeArea())
        .onAppear { settled = true }
        // The app's accent, for the mark, the wash and the rows' controls.
        .modifier(SignInAccentModifier())
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
    }

    private var filtered: [SignInBusinessChoice] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return businesses }
        return businesses.filter {
            $0.name.localizedCaseInsensitiveContains(needle)
                || ($0.handle?.localizedCaseInsensitiveContains(needle) ?? false)
        }
    }

    private var searchField: some View {
        HStack(spacing: SessionsSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(brand.surfacePrimaryTextSubdued)
                .accessibilityHidden(true)
            TextField(L10n.string("picker.search", table: .signIn), text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .frame(minHeight: 48)
        .background(brand.signInControlFill, in: RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.field, style: .continuous)
                .strokeBorder(brand.surfacePrimaryBorder.opacity(0.8), lineWidth: 1)
        }
    }

    private func row(_ business: SignInBusinessChoice, index: Int) -> some View {
        Button {
            Haptics.selection()
            onSelect(business)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                // The business's own theme, for its own mark: read inside the
                // avatar only, so the row's text keeps the page's contrast.
                Avatar(
                    name: business.name,
                    url: business.iconURL,
                    thumbHash: business.thumbHash,
                    size: 52,
                    rounded: true,
                    brandFill: true
                )
                .brandTheme(business.theme ?? brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(business.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(2)
                    if let tag = business.tag {
                        Pill(tag)
                            .padding(.vertical, 2)
                    }
                    if let handle = business.handle {
                        Text(verbatim: "@\(handle)")
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            .lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: SessionsSpacing.sm)
                if busyId == business.id {
                    ProgressView()
                        .tint(brand.surfacePrimaryTextSubdued)
                } else {
                    Image(systemName: "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.vertical, SessionsSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PickerRowStyle())
        .disabled(busyId != nil)
        .opacity(settled || reduceMotion ? 1 : 0)
        .offset(y: settled || reduceMotion ? 0 : 10)
        .animation(
            .spring(response: 0.42, dampingFraction: 0.86).delay(Double(min(index, 8)) * 0.045),
            value: settled
        )
    }
}

private struct PickerRowStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(brand.accentColor.opacity(configuration.isPressed ? 0.08 : 0))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
