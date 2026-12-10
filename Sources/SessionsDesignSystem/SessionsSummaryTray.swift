import SwiftUI

/// A checkout's bottom bar with its itemization folded into it: what is being
/// bought, quietly, at the leading edge, the one action (Pay) at the trailing
/// edge, and a tap on the summary raising the full itemization — each place,
/// the booking fee, each tax, the total — as a tray that is the bar growing
/// upward. The web's `CheckoutBarSummary` over `BookingTotalsDrawer`.
///
/// The tray is the bar's own surface, with no rule between them and a grabber
/// at its top. Nothing dims: the content above stays as it is, and a tap
/// anywhere on it, on the summary again, a swipe down on the tray, or the
/// action puts the tray away (the action's own handler should set
/// `isPresented` to false). It rises on a light spring with a slight
/// overshoot as its surface fades in, and drops quickly as it fades out;
/// under Reduce Motion it only fades.
///
/// Apply it to the scrolling body of a sheet, in place of a
/// `.safeAreaInset(edge: .bottom) { SessionsActionBar { … } }`:
///
/// ```swift
/// ScrollView { … }
///     .sessionsSummaryTray(
///         isPresented: $showsSummary,
///         title: detail.title,
///         detail: "2 places"
///     ) {
///         // The itemization.
///     } action: {
///         Button("Pay $59.00") { showsSummary = false; pay() }
///             .buttonStyle(.sessions(.primary, fullWidth: false))
///     }
/// ```
public extension View {
    /// - Parameters:
    ///   - isPresented: Whether the tray is up.
    ///   - isBarShown: False while the sheet has no summary to show: the bar
    ///     leaves (a sheet whose other states pin a plain button of their
    ///     own puts that in its own inset).
    ///   - title: The item's name, on one line beside a small chevron.
    ///   - detail: A second, quiet line, only when it adds something: the
    ///     place count, "1 spot held for you". Never a countdown.
    ///   - isEnabled: False when there is nothing to itemize yet: the summary
    ///     still names the item, without its chevron, and doesn't open.
    ///   - accessibilityHint: What a tap on the summary does.
    ///   - trayLabel: Names the risen itemization for VoiceOver ("Order
    ///     summary"); not drawn.
    ///   - tray: The itemization.
    ///   - action: The bar's trailing action, at its natural width.
    func sessionsSummaryTray<Tray: View, Action: View>(
        isPresented: Binding<Bool>,
        isBarShown: Bool = true,
        title: String,
        detail: String? = nil,
        isEnabled: Bool = true,
        accessibilityHint: String? = nil,
        trayLabel: String? = nil,
        @ViewBuilder tray: @escaping () -> Tray,
        @ViewBuilder action: @escaping () -> Action
    ) -> some View {
        modifier(SessionsSummaryTrayModifier(
            isPresented: isPresented,
            isBarShown: isBarShown,
            title: title,
            detail: detail,
            isEnabled: isEnabled,
            accessibilityHint: accessibilityHint,
            trayLabel: trayLabel,
            tray: tray,
            action: action
        ))
    }
}

public extension View {
    /// The same tray under a bar the caller draws itself — a checkout whose
    /// bar carries more than a name and one action (a step meter, a hold's
    /// countdown, a confirmation above Pay). The bar's own summary toggles
    /// `isPresented`; the tray rises out of its top edge, and a tap on the
    /// content above puts it away, exactly as ``sessionsSummaryTray(isPresented:isBarShown:title:detail:isEnabled:accessibilityHint:trayLabel:tray:action:)``.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the tray is up.
    ///   - isBarShown: False while there is no bar: nothing is inset.
    ///   - isEnabled: False when there is nothing to itemize.
    ///   - trayLabel: Names the risen itemization for VoiceOver.
    ///   - tray: The itemization.
    ///   - bar: The bar, inset at the bottom edge in place of a
    ///     `.safeAreaInset(edge: .bottom)`.
    func sessionsSummaryTray<Tray: View, Bar: View>(
        isPresented: Binding<Bool>,
        isBarShown: Bool = true,
        isEnabled: Bool = true,
        trayLabel: String? = nil,
        @ViewBuilder tray: @escaping () -> Tray,
        @ViewBuilder bar: @escaping () -> Bar
    ) -> some View {
        modifier(SessionsSummaryTrayBarModifier(
            isPresented: isPresented,
            isBarShown: isBarShown,
            isEnabled: isEnabled,
            trayLabel: trayLabel,
            tray: tray,
            bar: bar
        ))
    }
}

/// The summary line of a checkout's bar, over its full-width Pay: what the
/// order comes to ("Total", "2 spots") at the leading edge, and the amount
/// ("$59.00", "1 credit") at the trailing edge, with the chevron *before* it
/// so the amount stays flush with the bar's edge, and with the hold's line
/// under it. A tap raises the order summary; put it in a
/// ``SessionsActionBar``'s summary under
/// ``sessionsSummaryTray(isPresented:isBarShown:isEnabled:trayLabel:tray:bar:)``.
/// The session checkout and the product checkout both use it.
public struct SessionsSummaryToggle: View {
    private let label: String
    private let detail: String?
    private let value: String
    @Binding private var isPresented: Bool
    private let isEnabled: Bool
    private let accessibilityHint: String?

    @Environment(\.brandTheme) private var brand

    /// - Parameters:
    ///   - label: What is being bought (the class's name), or what the places are.
    ///   - detail: A quieter line under it, as the web's bar has: "3 spots".
    ///   - value: The amount, never truncated.
    ///   - isPresented: Whether the order summary is up.
    ///   - isEnabled: False when there is nothing to itemize: no chevron, no press.
    ///   - accessibilityHint: What a tap does ("Shows the order summary").
    public init(
        _ label: String,
        detail: String? = nil,
        value: String,
        isPresented: Binding<Bool>,
        isEnabled: Bool = true,
        accessibilityHint: String? = nil
    ) {
        self.label = label
        self.detail = detail
        self.value = value
        self._isPresented = isPresented
        self.isEnabled = isEnabled
        self.accessibilityHint = accessibilityHint
    }

    public var body: some View {
        Button { isPresented.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(SessionsTypography.rowTitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    if let detail {
                        Text(detail)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isEnabled {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .rotationEffect(.degrees(isPresented ? 180 : 0))
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                Text(value)
                    .font(SessionsTypography.numberMedium)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .contentTransition(.numericText())
                    // The amount never breaks or truncates; a long label
                    // wraps beside it instead.
                    .fixedSize()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isEnabled ? Text(isPresented ? L10n.string("summaryTray.expanded") : L10n.string("summaryTray.collapsed")) : Text(""))
        .accessibilityHint(isEnabled ? accessibilityHint.map { Text($0) } ?? Text("") : Text(""))
    }
}

private struct SessionsSummaryTrayBarModifier<Tray: View, Bar: View>: ViewModifier {
    @Binding var isPresented: Bool
    let isBarShown: Bool
    let isEnabled: Bool
    let trayLabel: String?
    let tray: () -> Tray
    let bar: () -> Bar

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 600
    @AccessibilityFocusState private var trayFocused: Bool

    private var open: Bool { isPresented && isEnabled && isBarShown }

    private var animation: Animation {
        if reduceMotion { return .easeOut(duration: 0.12) }
        return open ? SessionsMotion.trayRise : SessionsMotion.trayFall
    }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(open)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .overlay {
                // No dimming: an invisible layer that takes a tap anywhere
                // on the sheet as "put the tray away", as a menu does.
                if open {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { isPresented = false }
                        .accessibilityHidden(true)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isBarShown {
                    bar()
                        .background(alignment: .top) {
                            SummaryTrayRoom(
                                isPresented: $isPresented,
                                open: open,
                                maxTrayHeight: max(160, contentHeight * 0.85),
                                trayLabel: trayLabel,
                                trayFocused: $trayFocused,
                                tray: tray
                            )
                        }
                }
            }
            .animation(animation, value: open)
            .onChange(of: isEnabled && isBarShown) { _, enabled in
                if !enabled { isPresented = false }
            }
            .onChange(of: open) { _, now in
                if now { trayFocused = true }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: open) { _, now in now }
    }
}

/// The room above a bar's top edge that the tray stands in: it rises out of
/// the bar, and only what stands above the bar is drawn.
private struct SummaryTrayRoom<Tray: View>: View {
    @Binding var isPresented: Bool
    let open: Bool
    let maxTrayHeight: CGFloat
    let trayLabel: String?
    var trayFocused: AccessibilityFocusState<Bool>.Binding
    let tray: () -> Tray

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            if open {
                SummaryTrayPanel(trayLabel: trayLabel, close: { isPresented = false }, tray: tray)
                    .accessibilityFocused(trayFocused)
                    // Its surface fades in as it rises, and out as it drops.
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: maxTrayHeight, alignment: .bottom)
        .alignmentGuide(.top) { $0[.bottom] }
        .mask(alignment: .bottom) {
            Rectangle().frame(height: 4000)
        }
    }
}

public extension SessionsMotion {
    /// The tray rising from the bar: a light spring that overshoots a touch,
    /// settling in about 460 ms.
    static let trayRise = Animation.spring(duration: 0.46, bounce: 0.24)
    /// The tray dropping back into the bar: quick, accelerating away.
    static let trayFall = Animation.easeIn(duration: 0.24)
}

private struct SessionsSummaryTrayModifier<Tray: View, Action: View>: ViewModifier {
    @Binding var isPresented: Bool
    let isBarShown: Bool
    let title: String
    let detail: String?
    let isEnabled: Bool
    let accessibilityHint: String?
    let trayLabel: String?
    let tray: () -> Tray
    let action: () -> Action

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The height of the content above the bar, which the tray may take most
    /// of before it scrolls.
    @State private var contentHeight: CGFloat = 600
    /// Set when the tray is put away from within (the summary, a tap behind
    /// it, a swipe, escape), so VoiceOver comes back to the summary. Not when
    /// the action closes it: Pay's payment sheet or spinner is where focus goes.
    @State private var refocusesSummary = false

    private var open: Bool { isPresented && isEnabled && isBarShown }

    private var animation: Animation {
        if reduceMotion { return .easeOut(duration: 0.12) }
        return open ? SessionsMotion.trayRise : SessionsMotion.trayFall
    }

    func body(content: Content) -> some View {
        content
            // While the tray stands on it, the sheet under it is out of reach
            // for VoiceOver as it is for a finger.
            .accessibilityHidden(open)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .overlay {
                // No dimming: an invisible layer that takes a tap anywhere
                // on the sheet as "put the tray away", as a menu does.
                if open {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            refocusesSummary = true
                            isPresented = false
                        }
                        .accessibilityHidden(true)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isBarShown {
                SessionsSummaryTrayBar(
                    isPresented: $isPresented,
                    refocusesSummary: $refocusesSummary,
                    open: open,
                    title: title,
                    detail: detail,
                    isEnabled: isEnabled,
                    accessibilityHint: accessibilityHint,
                    trayLabel: trayLabel,
                    maxTrayHeight: max(160, contentHeight * 0.85),
                    tray: tray,
                    action: action
                )
                .transition(.opacity)
                }
            }
            .animation(animation, value: open)
            // Nothing left to itemize closes it, so it isn't up again the
            // next time there is.
            .onChange(of: isEnabled && isBarShown) { _, enabled in
                if !enabled { isPresented = false }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: open) { _, now in now }
    }
}

private struct SessionsSummaryTrayBar<Tray: View, Action: View>: View {
    @Binding var isPresented: Bool
    @Binding var refocusesSummary: Bool
    let open: Bool
    let title: String
    let detail: String?
    let isEnabled: Bool
    let accessibilityHint: String?
    let trayLabel: String?
    let maxTrayHeight: CGFloat
    let tray: () -> Tray
    let action: () -> Action

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.sessionsBarHairline) private var hairline
    @AccessibilityFocusState private var trayFocused: Bool
    @AccessibilityFocusState private var summaryFocused: Bool

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // At the largest text sizes the name gets the bar's width,
                // with the action under it.
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    action()
                        .padding(.horizontal, SessionsSpacing.lg)
                        .padding(.bottom, SessionsSpacing.md)
                }
            } else {
                HStack(spacing: 0) {
                    summary
                    action()
                        .padding(.vertical, SessionsSpacing.md)
                        .padding(.trailing, SessionsSpacing.lg)
                        .layoutPriority(1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, SessionsSpacing.xs)
        .frame(maxWidth: .infinity)
        .background { BarSurface(brand: brand).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) {
            // The bar's hairline, gone while the tray stands on it (the two
            // are one surface), unless the app sets its own, which stays in
            // every state.
            if !open || hairline != nil {
                Rectangle()
                    .fill(hairline ?? Color.sessionsSeparator)
                    .frame(height: 0.5)
                    .transition(.opacity)
            }
        }
        // Behind the bar, so it rises out of it rather than over it; only
        // what stands above the bar's top edge is drawn.
        .background(alignment: .top) {
            ZStack(alignment: .bottom) {
                if open {
                    // Its surface fades in as it rises, and out as it drops.
                    panel
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            // Room for the tray to stand in; past it, the itemization scrolls.
            .frame(maxWidth: .infinity)
            .frame(height: maxTrayHeight, alignment: .bottom)
            .alignmentGuide(.top) { $0[.bottom] }
            .mask(alignment: .bottom) {
                Rectangle().frame(height: 4000)
            }
        }
        .onChange(of: open) { _, now in
            // Focus follows the tray up, and comes back to the summary as
            // it drops — when it was put away from here, not by the action,
            // whose payment sheet or progress is where VoiceOver goes next.
            if now {
                trayFocused = true
            } else if refocusesSummary {
                summaryFocused = true
            }
            refocusesSummary = false
        }
    }

    /// The item's name with a chevron, and the quiet line under it: the whole
    /// leading part of the bar, out to its edges, is the press.
    private var summary: some View {
        Button {
            if isPresented { refocusesSummary = true }
            isPresented.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SessionsSpacing.xs) {
                    Text(title)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(brand.surfacePrimaryText)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    if isEnabled {
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                            .rotationEffect(.degrees(open ? 180 : 0))
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                if let detail {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                        .lineLimit(1)
                        .contentTransition(.interpolate)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            // The bar's own insets, inside the press, so it reaches its edges.
            .padding(.leading, SessionsSpacing.lg)
            .padding(.trailing, SessionsSpacing.sm)
            .padding(.vertical, SessionsSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isEnabled ? Text(open ? L10n.string("summaryTray.expanded") : L10n.string("summaryTray.collapsed")) : Text(""))
        .accessibilityHint(accessibilityHint.map { Text($0) } ?? Text(""))
        .accessibilityFocused($summaryFocused)
    }

    /// Puts the tray away from within it (a swipe, escape).
    private func close() {
        refocusesSummary = true
        isPresented = false
    }

    private var panel: some View {
        SummaryTrayPanel(trayLabel: trayLabel, close: close, tray: tray)
            .accessibilityFocused($trayFocused)
    }
}

/// The risen itemization: a grabber, the tray's content (scrolling past the
/// room it has), on the bar's surface reaching on under the bar.
private struct SummaryTrayPanel<Tray: View>: View {
    let trayLabel: String?
    /// Puts the tray away.
    let close: () -> Void
    let tray: () -> Tray

    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            // A grabber, as on a sheet, so it reads as something that rose.
            Capsule()
                .fill(Color.sessionsSubduedText.opacity(0.35))
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.bottom, SessionsSpacing.xs)
                .accessibilityHidden(true)
            // Short enough, the itemization stands whole; longer, it scrolls
            // in the room the tray has.
            ViewThatFits(in: .vertical) {
                tray()
                ScrollView { tray() }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.top, SessionsSpacing.sm)
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.bottom, SessionsSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            // Reaches on under the bar, so the spring's overshoot never opens
            // a gap between the two.
            BarSurface(brand: brand)
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: brand.radii.sheet,
                    topTrailingRadius: brand.radii.sheet,
                    style: .continuous
                ))
                .padding(.bottom, -32)
                .shadow(color: Color.black.opacity(0.12), radius: 16, y: -6)
        }
        // A swipe down on it puts it away, as its grabber promises.
        .gesture(DragGesture(minimumDistance: 12).onEnded { drag in
            if drag.translation.height > 40 { close() }
        })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(trayLabel.map { Text($0) } ?? Text(""))
        // VoiceOver's escape puts it away.
        .accessibilityAction(.escape) { close() }
    }
}

/// The bar's material, tinted with the page's surface under a business's
/// brand, as ``SessionsActionBar`` draws it.
private struct BarSurface: View {
    let brand: BrandTheme

    var body: some View {
        ZStack {
            Rectangle().fill(.bar)
            if !brand.isSessionsOwn {
                brand.surfaceSecondaryBackground.opacity(0.85)
            }
        }
    }
}
