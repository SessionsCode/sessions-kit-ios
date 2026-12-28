import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// A checkout's bottom bar with its itemization folded into it: what is being
/// bought, quietly, at the leading edge, the one action (Pay) at the trailing
/// edge, and a tap on the summary raising the full itemization — each place,
/// the booking fee, each tax, the total — as a tray that is the bar growing
/// upward. The web's `CheckoutBarSummary` over `BookingTotalsDrawer`.
///
/// The tray is the bar's own surface, with no rule between them and a grabber
/// at its top — on the bar too while the tray is put away, so it reads as
/// something to pull up. Nothing dims, and the content above stays in reach,
/// one layer with the tray as the web's drawer and Android's are: a tap on it
/// does what it always does and leaves the tray up. The summary again, the
/// grabber or a drag down puts it away. It moves as a
/// sheet does: a finger on the bar or the tray carries it up and down 1:1,
/// and on letting go it springs open or away by where it was headed (past
/// halfway, or flicked); a pull past open gives less and less. Its content
/// never scrolls on its own unless it is taller than its room. Under Reduce
/// Motion a tap only fades it.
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
    /// content above stays in reach, exactly as ``sessionsSummaryTray(isPresented:isBarShown:title:detail:isEnabled:accessibilityHint:trayLabel:tray:action:)``.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the tray is up.
    ///   - isBarShown: False while there is no bar: nothing is inset.
    ///   - isEnabled: False when there is nothing to itemize.
    ///   - isBusy: True while the checkout is being made: a progress line
    ///     sweeps end to end along the top edge — the tray's while it is up,
    ///     riding it as it moves, else the bar's. Keep it false while
    ///     Stripe's own sheet stands over the checkout.
    ///   - tucksUnderKeyboard: While the keyboard is up and the tray put
    ///     away, the bar sinks under the keyboard, as the web's fixed bar
    ///     does, rather than riding up over a form being typed in. Off by
    ///     default, so a checkout's Pay stays in reach while typing; on for a
    ///     sheet whose fields are a party's names, not what Pay needs.
    ///   - trayLabel: Names the risen itemization for VoiceOver.
    ///   - tray: The itemization.
    ///   - bar: The bar, inset at the bottom edge in place of a
    ///     `.safeAreaInset(edge: .bottom)`.
    func sessionsSummaryTray<Tray: View, Bar: View>(
        isPresented: Binding<Bool>,
        isBarShown: Bool = true,
        isEnabled: Bool = true,
        isBusy: Bool = false,
        tucksUnderKeyboard: Bool = false,
        trayLabel: String? = nil,
        @ViewBuilder tray: @escaping () -> Tray,
        @ViewBuilder bar: @escaping () -> Bar
    ) -> some View {
        modifier(SessionsSummaryTrayBarModifier(
            isPresented: isPresented,
            isBarShown: isBarShown,
            isEnabled: isEnabled,
            isBusy: isBusy,
            tucksUnderKeyboard: tucksUnderKeyboard,
            trayLabel: trayLabel,
            tray: tray,
            bar: bar
        ))
    }
}

/// The summary line of a checkout's bar, over its full-width Pay: what the
/// order is ("Vinyasa Flow", "Total") at the leading edge with the chevron
/// beside it and an optional quiet line under it ("3 spots"), and the amount
/// ("$59.00", "1 credit") alone at the trailing edge, flush with the bar's.
/// A held place's countdown leads the quiet line (`detailAccessory`), so a
/// hold never adds a row. A tap raises the order summary; put it in a
/// ``SessionsActionBar``'s summary under
/// ``sessionsSummaryTray(isPresented:isBarShown:isEnabled:isBusy:tucksUnderKeyboard:trayLabel:tray:bar:)``.
/// The session checkout and the product checkout both use it.
public struct SessionsSummaryToggle<Accessory: View>: View {
    private let label: String
    private let detail: String?
    private let detailAccessory: Accessory?
    private let value: String
    @Binding private var isPresented: Bool
    private let isEnabled: Bool
    private let accessibilityHint: String?
    private let spokenLabel: String?
    private let isValuePending: Bool

    @Environment(\.brandTheme) private var brand

    /// - Parameters:
    ///   - label: What is being bought (the class's name), or what the places are.
    ///   - detail: A quieter line under it, as the web's bar has: "3 spots".
    ///   - value: The amount, never truncated.
    ///   - isPresented: Whether the order summary is up.
    ///   - isEnabled: False when there is nothing to itemize: no chevron, no press.
    ///   - accessibilityHint: What a tap does ("Shows the order summary").
    ///   - detailAccessory: What leads the quiet line, before `detail`: a
    ///     hold's ring and time ("◔ 6 min · 3 spots"). Nil for nothing.
    ///   - spokenLabel: What VoiceOver says in place of label, detail and
    ///     value read in screen order: "Total, $30.00, Then $50 per month",
    ///     so today's charge comes before what renews and "/month" is
    ///     spoken. Nil reads the row as drawn.
    ///   - isValuePending: The amount isn't priced yet (tax still being
    ///     worked out): `value` is a stand-in of the same shape, drawn as a
    ///     placeholder of its size, so the real figure lands in its place
    ///     and no figure that is about to change is ever read.
    public init(
        _ label: String,
        detail: String? = nil,
        value: String,
        isPresented: Binding<Bool>,
        isEnabled: Bool = true,
        accessibilityHint: String? = nil,
        spokenLabel: String? = nil,
        isValuePending: Bool = false,
        detailAccessory: Accessory?
    ) {
        self.spokenLabel = spokenLabel
        self.isValuePending = isValuePending
        self.label = label
        self.detail = detail
        self.detailAccessory = detailAccessory
        self.value = value
        self._isPresented = isPresented
        self.isEnabled = isEnabled
        self.accessibilityHint = accessibilityHint
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Up: the tray says it all line by line, so the bar keeps only the
    /// turned chevron, and the tray's last line sits right on the bar.
    private var collapsed: Bool { isPresented && isEnabled }

    /// Up, the row takes no height of its own: its chevron stands in the
    /// room the tray's bottom padding and the bar's top one already leave
    /// between the order card and the action, centred on the bar's top edge
    /// (the bar drops its spacing under a folded summary, so the action keeps
    /// its own top padding). Android's `TrayFoldedChevronLift` is the same.
    static var foldedRoom: CGFloat { SessionsSpacing.md * 2 }

    public var body: some View {
        Button { isPresented.toggle() } label: {
            Group {
                if collapsed {
                    // The chevron, turned over, alone on a short row: what
                    // puts the tray away, with no blank band of a faded
                    // summary between the tray and the action.
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .rotationEffect(.degrees(180))
                        .frame(maxWidth: .infinity, minHeight: Self.foldedRoom, maxHeight: Self.foldedRoom)
                        // Spoken as what the row is, not the symbol's own
                        // name ("Up"): the same words as the summary line
                        // it stands in for, then "Expanded".
                        .accessibilityLabel(Text([label, detail, value].compactMap { $0?.nilIfBlankSummary }.joined(separator: ", ")))
                        .transition(.opacity)
                } else {
                    summaryLine
                        .transition(.opacity)
                }
            }
            // The whole width of the room is the press.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .modifier(SpokenLabel(text: spokenLabel))
        .accessibilityValue(isEnabled ? Text(isPresented ? L10n.string("summaryTray.expanded") : L10n.string("summaryTray.collapsed")) : Text(""))
        .accessibilityHint(isEnabled ? accessibilityHint.map { Text($0) } ?? Text("") : Text(""))
        // Folded, the row lays out at no height and the chevron's room hangs
        // above it, up over the bar's top padding and the tray's bottom one:
        // drawn, pressed and focused there, so no band opens between the
        // card and the action. Outside the button, so VoiceOver's frame is
        // the room the chevron is drawn in.
        .frame(height: collapsed ? 0 : nil, alignment: .bottom)
    }

    /// The amount beside what it pays for; at accessibility text sizes,
    /// where the two can't share a line, the amount under it, kept whole on
    /// one line.
    private var summaryLine: some View {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        labelColumn
                        amount
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
                        labelColumn
                            .frame(maxWidth: .infinity, alignment: .leading)
                        amount
                            // The amount never breaks or truncates; a long label
                            // wraps beside it instead.
                            .fixedSize()
                    }
                }
            }
            .frame(minHeight: 44)
    }

    /// What is being bought, its chevron, and the quiet line under it.
    private var labelColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            // The chevron rides beside what it opens, the label, not
            // the amount.
            HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs) {
                Text(label)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                if isEnabled {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsSubduedText)
                        .rotationEffect(.degrees(isPresented ? 180 : 0))
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            // One quiet line, however much it carries: a hold's
            // countdown leads it, then "3 spots", so a hold never
            // makes the bar taller than a detail does.
            if detailAccessory != nil || detail != nil {
                HStack(alignment: .center, spacing: SessionsSpacing.xs) {
                    detailAccessory
                    if detailAccessory != nil, detail != nil {
                        Text(verbatim: "·")
                            .accessibilityHidden(true)
                    }
                    if let detail {
                        Text(detail)
                            .lineLimit(detailAccessory == nil ? nil : 1)
                    }
                }
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
            }
        }
    }

    private var amount: some View {
        Text(value)
            .font(SessionsTypography.numberMedium)
            .foregroundStyle(brand.surfacePrimaryText)
            .contentTransition(.numericText())
            .redacted(reason: isValuePending ? .placeholder : [])
    }
}

public extension SessionsSummaryToggle where Accessory == EmptyView {
    /// A summary line with nothing leading its quiet line.
    init(
        _ label: String,
        detail: String? = nil,
        value: String,
        isPresented: Binding<Bool>,
        isEnabled: Bool = true,
        accessibilityHint: String? = nil,
        spokenLabel: String? = nil,
        isValuePending: Bool = false
    ) {
        self.init(
            label,
            detail: detail,
            value: value,
            isPresented: isPresented,
            isEnabled: isEnabled,
            accessibilityHint: accessibilityHint,
            spokenLabel: spokenLabel,
            isValuePending: isValuePending,
            detailAccessory: nil
        )
    }
}

/// Replaces a combined element's label only when there is one to say.
private struct SpokenLabel: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content.accessibilityLabel(Text(text))
        } else {
            content
        }
    }
}

private struct SessionsSummaryTrayBarModifier<Tray: View, Bar: View>: ViewModifier {
    @Binding var isPresented: Bool
    let isBarShown: Bool
    let isEnabled: Bool
    let isBusy: Bool
    let tucksUnderKeyboard: Bool
    let trayLabel: String?
    let tray: () -> Tray
    let bar: () -> Bar

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 600
    /// How far a finger has moved the tray from where it stands, while one is on it.
    @State private var drag: CGFloat?
    /// The tray's height, measured, for how far is far enough.
    @State private var trayHeight: CGFloat = 0
    @AccessibilityFocusState private var trayFocused: Bool

    private var open: Bool { isPresented && isEnabled && isBarShown }

    func body(content: Content) -> some View {
        content
            // No dimming and no catch layer: the sheet stays in reach with
            // the tray up, for a finger and VoiceOver, one layer with the
            // tray as on the web and Android. The summary, the grabber or a
            // drag down puts it away.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isBarShown {
                    bar()
                        // A ``SessionsActionBar`` closes up under a summary
                        // that has folded to its chevron.
                        .environment(\.sessionsSummaryFolded, open)
                        .overlay(alignment: .top) {
                            SummaryTrayRestingGrabber(shown: isEnabled && !open && drag == nil)
                        }
                        .summaryTrayDrag(isPresented: $isPresented, drag: $drag, trayHeight: trayHeight, isEnabled: isEnabled)
                        .background(alignment: .top) {
                            SummaryTrayRoom(
                                isPresented: $isPresented,
                                drag: $drag,
                                panelHeight: $trayHeight,
                                open: open,
                                isBusy: isBusy,
                                maxTrayHeight: max(160, contentHeight * 0.85),
                                trayLabel: trayLabel,
                                trayFocused: $trayFocused,
                                close: { isPresented = false },
                                tray: tray
                            )
                        }
                        .summaryBarTucksUnderKeyboard(tucksUnderKeyboard && !open && drag == nil)
                }
            }
            .animation(SummaryTrayMotion.animation(open: open, reduceMotion: reduceMotion), value: open)
            .onChange(of: isEnabled && isBarShown) { _, enabled in
                if !enabled { isPresented = false }
            }
            .onChange(of: open) { _, now in
                if now { trayFocused = true }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: open) { _, now in now }
    }
}

private extension View {
    /// While the keyboard is up, the bar stays where it stands and goes
    /// under the keyboard, as the web's fixed bar does, rather than riding up
    /// over the form being typed in: a tall bar on the keyboard read as the
    /// tray rising. Only with the tray put away, and only where the caller
    /// asks (`tucksUnderKeyboard`).
    func summaryBarTucksUnderKeyboard(_ enabled: Bool) -> some View {
        modifier(SummaryBarKeyboardTuck(enabled: enabled))
    }
}

/// The bar sinking under the keyboard as it rises, and back as it goes.
/// Its inset stays, so the form above scrolls as it did.
private struct SummaryBarKeyboardTuck: ViewModifier {
    let enabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyboardUp = false
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        let tucked = enabled && keyboardUp
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .offset(y: tucked && !reduceMotion ? height : 0)
            .opacity(tucked ? 0 : 1)
            .allowsHitTesting(!tucked)
            .accessibilityHidden(tucked)
            #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                // A hardware keyboard's shortcut bar is no keyboard to tuck under.
                settle(up: frame.height > 120, note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
                settle(up: false, note)
            }
            #endif
    }

    #if os(iOS)
    /// Moves with the keyboard, over its own duration.
    private func settle(up: Bool, _ note: Notification) {
        guard up != keyboardUp else { return }
        let duration = (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .easeOut(duration: duration)) {
            keyboardUp = up
        }
    }
    #endif
}

/// The tray's motion, shared by a tap and a finger letting go.
enum SummaryTrayMotion {
    static func animation(open: Bool, reduceMotion: Bool, velocity: CGFloat = 0) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.12) }
        return open
            ? .interpolatingSpring(duration: 0.42, bounce: 0.12, initialVelocity: velocity)
            : .interpolatingSpring(duration: 0.32, bounce: 0, initialVelocity: velocity)
    }

    /// A pull past where the tray can go gives less and less, as a sheet's does.
    static func rubberBand(_ overshoot: CGFloat) -> CGFloat {
        let limit: CGFloat = 60
        return limit * (1 - 1 / (overshoot / limit * 0.55 + 1))
    }
}

private extension View {
    /// A vertical drag on the bar moves the tray: up raises it under the
    /// finger, down puts it away.
    func summaryTrayDrag(isPresented: Binding<Bool>, drag: Binding<CGFloat?>, trayHeight: CGFloat, isEnabled: Bool) -> some View {
        modifier(SummaryTrayDrag(isPresented: isPresented, drag: drag, trayHeight: trayHeight, isEnabled: isEnabled))
    }
}

/// The finger on the bar or the tray: the tray follows it 1:1, and on letting
/// go settles open or away by where it was headed.
private struct SummaryTrayDrag: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var drag: CGFloat?
    let trayHeight: CGFloat
    let isEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // With the tray away, a drag down on the bar has nothing of the
        // tray's to move: it is the sheet's, as on any sheet.
        content.summaryTrayPan(isEnabled: isEnabled, allowsDownward: isPresented) { translation in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { drag = translation }
        } onEnded: { translation, velocity in
            SummaryTraySettle.settle(
                moved: translation,
                velocity: velocity,
                predicted: translation + velocity * SummaryTraySettle.projection,
                trayHeight: max(trayHeight, 1),
                isPresented: $isPresented,
                drag: $drag,
                reduceMotion: reduceMotion
            )
        }
    }
}

private extension View {
    /// A vertical pan that is the tray's alone. On iPhone it is UIKit's, so
    /// the sheet the checkout stands in waits for it: a drag on the tray or
    /// its bar moves the tray and never the sheet as well. A drag that starts
    /// sideways is left to whatever else wants it.
    @ViewBuilder
    func summaryTrayPan(
        isEnabled: Bool,
        allowsDownward: Bool,
        onChanged: @escaping (CGFloat) -> Void,
        onEnded: @escaping (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    ) -> some View {
        #if os(iOS)
        gesture(SummaryTrayPan(isEnabled: isEnabled, allowsDownward: allowsDownward, onChanged: onChanged, onEnded: onEnded))
        #else
        gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { onChanged($0.translation.height) }
                .onEnded { onEnded($0.translation.height, $0.velocity.height) },
            isEnabled: isEnabled
        )
        #endif
    }
}

#if os(iOS)
/// The tray's pan, in UIKit so it can hold the sheet's own pan off: the
/// sheet's recognizer, on a view the tray stands in, waits for this one to
/// fail, so the sheet only moves for drags the tray didn't take.
private struct SummaryTrayPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    /// False where a drag down has nothing to move: it is left to the sheet.
    let allowsDownward: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> TrayPanRecognizer {
        TrayPanRecognizer()
    }

    func updateUIGestureRecognizer(_ recognizer: TrayPanRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
        recognizer.allowsDownward = allowsDownward
    }

    func handleUIGestureRecognizerAction(_ recognizer: TrayPanRecognizer, context: Context) {
        let translation = recognizer.translation(in: nil).y
        switch recognizer.state {
        case .began, .changed:
            onChanged(translation)
        case .ended, .cancelled:
            onEnded(translation, recognizer.velocity(in: nil).y)
        default:
            break
        }
    }

    final class TrayPanRecognizer: UIPanGestureRecognizer {
        var allowsDownward = true
        private var start: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if start == nil { start = touches.first?.location(in: nil) }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            // Sideways first, or down with nothing to put away: not the
            // tray's. Judged once the finger has really moved, as UIKit's own
            // pan waits, so a wobble at the start doesn't lose a drag.
            if state == .possible, let start, let point = touches.first?.location(in: nil) {
                let dx = point.x - start.x, dy = point.y - start.y
                if hypot(dx, dy) < 10 { super.touchesMoved(touches, with: event); return }
                if abs(dx) > abs(dy) || (!allowsDownward && dy > 0) {
                    state = .failed
                    return
                }
            }
            super.touchesMoved(touches, with: event)
        }

        override func reset() {
            super.reset()
            start = nil
        }

        /// A pan on a view the tray stands in (the sheet's own drag) or on a
        /// scroll view the tray is drawn over (the page's scroll) waits for
        /// this one: while the tray is under the finger, nothing else moves.
        override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer, let mine = view, let theirs = other.view, theirs !== mine else {
                return super.shouldBeRequiredToFail(by: other)
            }
            return mine.isDescendant(of: theirs) || (theirs is UIScrollView && theirs.isDescendant(of: mine))
        }
    }
}
#endif

enum SummaryTraySettle {
    /// How far ahead a finger's speed carries where it was headed, in
    /// seconds of travel.
    static let projection: CGFloat = 0.2

    /// Where the finger left the tray, and where it was headed, decide it:
    /// past halfway, or flicked, it goes that way.
    @MainActor
    static func settle(
        moved: CGFloat,
        velocity: CGFloat,
        predicted: CGFloat,
        trayHeight: CGFloat,
        isPresented: Binding<Bool>,
        drag: Binding<CGFloat?>,
        reduceMotion: Bool
    ) {
        let wasOpen = isPresented.wrappedValue
        let start: CGFloat = wasOpen ? 0 : trayHeight
        let headed = min(max(start + predicted, 0), trayHeight)
        let opens: Bool
        if abs(velocity) > 500 {
            opens = velocity < 0
        } else {
            opens = headed < trayHeight / 2
        }
        let at = min(max(start + moved, 0), trayHeight)
        let remaining = (opens ? 0 : trayHeight) - at
        // The spring carries on at the speed the finger let go at.
        let relative = abs(remaining) > 1 ? velocity / remaining : 0
        withAnimation(SummaryTrayMotion.animation(open: opens, reduceMotion: reduceMotion, velocity: relative)) {
            drag.wrappedValue = nil
            isPresented.wrappedValue = opens
        }
    }
}

/// The room above a bar's top edge that the tray stands in: it rises out of
/// the bar under a finger or a tap, and only what stands above the bar is
/// drawn. Along its top edge — the bar's, with the tray away — runs the
/// checkout's progress while it is busy, end to end.
private struct SummaryTrayRoom<Tray: View>: View {
    @Binding var isPresented: Bool
    @Binding var drag: CGFloat?
    /// The tray's height, measured here for the drag on the bar.
    @Binding var panelHeight: CGFloat
    let open: Bool
    let isBusy: Bool
    let maxTrayHeight: CGFloat
    let trayLabel: String?
    var trayFocused: AccessibilityFocusState<Bool>.Binding
    /// Puts the tray away from within it (a swipe, escape).
    let close: () -> Void
    let tray: () -> Tray

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandTheme) private var brand

    /// Where it stands away: past the bar's edge by the progress line's
    /// height too, as that much below the edge is drawn.
    private var awayOffset: CGFloat { panelHeight + SummaryTrayProgress.height }

    /// How far below where it stands open the tray is: 0 open, under the bar
    /// away, and wherever a finger has it in between. Pulled past open it
    /// gives, as a sheet does. Under Reduce Motion a tap only fades it.
    private var offset: CGFloat {
        if reduceMotion, drag == nil { return 0 }
        let start: CGFloat = open ? 0 : awayOffset
        guard let drag else { return start }
        let at = start + drag
        if at < 0 { return -SummaryTrayMotion.rubberBand(-at) }
        return min(at, awayOffset)
    }

    /// How much of the tray stands above the bar: where its top edge is.
    private var risen: CGFloat {
        if reduceMotion, drag == nil { return open ? panelHeight : 0 }
        return max(0, panelHeight - offset)
    }

    /// Up, or on its way: drawn and in reach.
    private var shown: Bool { open || drag != nil }

    /// How far in from each side the tray's rounded top corner is, at the
    /// progress line's middle.
    private var cornerInset: CGFloat {
        let r = brand.radii.sheet
        let y = SummaryTrayProgress.height / 2
        guard r > y else { return 0 }
        return r - (r * r - (r - y) * (r - y)).squareRoot()
    }

    /// Set while the tray drops away after it is put down, so it is drawn
    /// until it is under the bar.
    @State private var dropping = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // Away and settled, the tray isn't there at all — not merely
            // hidden — so VoiceOver and the accessibility tree never find a
            // closed drawer's lines, as a system sheet's dismissed content
            // isn't there. It is drawn from the moment a finger or a tap
            // raises it.
            if shown || dropping {
                SummaryTrayPanel(
                    trayLabel: trayLabel,
                    raised: shown,
                    canDrag: open,
                    onDrag: { translation in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) { drag = translation }
                    },
                    onRelease: { translation, velocity in
                        SummaryTraySettle.settle(
                            moved: translation,
                            velocity: velocity,
                            predicted: translation + velocity * SummaryTraySettle.projection,
                            trayHeight: max(panelHeight, 1),
                            isPresented: $isPresented,
                            drag: $drag,
                            reduceMotion: reduceMotion
                        )
                    },
                    close: close,
                    tray: tray
                )
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
                .accessibilityFocused(trayFocused)
                .accessibilityHidden(!open)
                .allowsHitTesting(open)
                // Unmeasured, it would stand up for a frame before it knows
                // how far down to go.
                .opacity(panelHeight == 0 || (reduceMotion && !shown) ? 0 : 1)
                .offset(y: offset)
                // Raised by a tap, it rises out of the bar from under it.
                .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }

            // The checkout's progress, end to end along whichever edge is
            // the top — the tray's while it is up, riding it as it moves,
            // else the bar's, in place of its hairline.
            if isBusy {
                // Along the tray's top it starts where the rounded corners
                // meet the line's height, never out past them; along the
                // bar's it runs edge to edge.
                SummaryTrayProgress()
                    .padding(.horizontal, risen > SummaryTrayProgress.height ? cornerInset : 0)
                    .offset(y: SummaryTrayProgress.height - risen)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: maxTrayHeight, alignment: .bottom)
        .alignmentGuide(.top) { $0[.bottom] }
        // Only what stands above the bar shows, and the progress line's own
        // height under its edge.
        .mask(alignment: .bottom) {
            Rectangle().frame(height: 4000).offset(y: SummaryTrayProgress.height)
        }
        .animation(.easeOut(duration: 0.2), value: isBusy)
        .onChange(of: shown) { _, now in
            guard !now else { dropping = false; return }
            // Drawn while it drops; gone once it is under the bar.
            dropping = true
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                if !shown {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { dropping = false }
                }
            }
        }
    }
}

/// A checkout's progress while it is busy: a bar sweeping across the full
/// width, end to end, sat on the tray's or the bar's top edge in place of
/// its hairline — a still, dimmer fill under Reduce Motion. Never a step
/// count: nothing is ever drawn half done.
struct SummaryTrayProgress: View {
    static let height: CGFloat = 2

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(Color.sessionsSeparator)
            .overlay {
                if reduceMotion {
                    Rectangle().fill(brand.accentColor.opacity(0.6))
                } else {
                    RunningBar(color: brand.accentColor)
                }
            }
            .clipped()
            .frame(height: Self.height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text(L10n.string("summaryTray.busy")))
            .accessibilityAddTraits(.updatesFrequently)
    }
}

public extension SessionsMotion {
    /// The tray rising from the bar: a spring that settles quickly with
    /// barely an overshoot, as a sheet does.
    static let trayRise = Animation.spring(duration: 0.42, bounce: 0.12)
    /// The tray dropping back into the bar: a quick spring with no bounce.
    static let trayFall = Animation.spring(duration: 0.32, bounce: 0)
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
    /// How far a finger has moved the tray, while one is on it.
    @State private var drag: CGFloat?
    /// The tray's height, measured, for how far is far enough.
    @State private var trayHeight: CGFloat = 0
    /// Set when the tray is put away from within (the summary, a swipe,
    /// escape), so VoiceOver comes back to the summary. Not when
    /// the action closes it: Pay's payment sheet or spinner is where focus goes.
    @State private var refocusesSummary = false

    private var open: Bool { isPresented && isEnabled && isBarShown }

    func body(content: Content) -> some View {
        content
            // No dimming and no catch layer: the sheet stays in reach with
            // the tray up, as on the web and Android; the summary, the
            // grabber or a drag down puts it away.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isBarShown {
                SessionsSummaryTrayBar(
                    isPresented: $isPresented,
                    refocusesSummary: $refocusesSummary,
                    drag: $drag,
                    trayHeight: $trayHeight,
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
            .animation(SummaryTrayMotion.animation(open: open, reduceMotion: reduceMotion), value: open)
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
    @Binding var drag: CGFloat?
    @Binding var trayHeight: CGFloat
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
        .overlay(alignment: .top) {
            SummaryTrayRestingGrabber(shown: isEnabled && !open && drag == nil)
        }
        .summaryTrayDrag(isPresented: $isPresented, drag: $drag, trayHeight: trayHeight, isEnabled: isEnabled)
        // Behind the bar, so it rises out of it rather than over it; only
        // what stands above the bar's top edge is drawn.
        .background(alignment: .top) {
            SummaryTrayRoom(
                isPresented: $isPresented,
                drag: $drag,
                panelHeight: $trayHeight,
                open: open,
                isBusy: false,
                maxTrayHeight: maxTrayHeight,
                trayLabel: trayLabel,
                trayFocused: $trayFocused,
                close: close,
                tray: tray
            )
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
}

/// The grabber on the bar while its tray is put away, in the place the risen
/// tray's own stands: says the bar can be pulled up before anyone tries.
/// Gone while the tray is up or under a finger, where the tray's takes over,
/// and on a bar with nothing to raise.
struct SummaryTrayRestingGrabber: View {
    let shown: Bool

    var body: some View {
        Capsule()
            .fill(Color.sessionsSubduedText.opacity(0.35))
            .frame(width: 36, height: 5)
            .padding(.top, 6)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: shown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The risen itemization: a grabber, the tray's content, on the bar's surface
/// reaching on under the bar. It stands whole — the whole tray moves under
/// the finger, never its content on its own — and only an itemization taller
/// than the room it has scrolls.
private struct SummaryTrayPanel<Tray: View>: View {
    let trayLabel: String?
    /// Up, or under a finger: its shadow shows.
    let raised: Bool
    /// Up and settled: a finger can carry it.
    let canDrag: Bool
    /// The finger's travel while it carries the tray.
    let onDrag: (CGFloat) -> Void
    /// The finger lifting: its travel and speed.
    let onRelease: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    /// Puts the tray away.
    let close: () -> Void
    let tray: () -> Tray

    @Environment(\.brandTheme) private var brand
    /// The itemization's own height, so the tray is no taller than it.
    @State private var contentHeight: CGFloat = 0
    /// Taller than the room the tray has: it scrolls, and the tray is then
    /// carried by its grabber alone, as a sheet with a scrolling list is.
    @State private var overflows = false

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            // A grabber, as on a sheet, so it reads as something that moves.
            Capsule()
                .fill(Color.sessionsSubduedText.opacity(0.35))
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.vertical, SessionsSpacing.sm)
                .contentShape(Rectangle())
                .padding(.vertical, -SessionsSpacing.sm)
                .padding(.bottom, SessionsSpacing.xs)
                .summaryTrayPan(isEnabled: canDrag && overflows, allowsDownward: true, onChanged: onDrag, onEnded: onRelease)
                .accessibilityHidden(true)
            // The whole itemization stands, the tray moving under the finger;
            // only when it is taller than its room does it scroll.
            ScrollView {
                tray()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollDisabled(!overflows)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height > geometry.containerSize.height + 0.5
            } action: { _, now in
                overflows = now
            }
        }
        .padding(.top, SessionsSpacing.sm)
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.bottom, SessionsSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .summaryTrayPan(isEnabled: canDrag && !overflows, allowsDownward: true, onChanged: onDrag, onEnded: onRelease)
        .background(alignment: .top) {
            // Reaches on under the bar, so a pull past open never opens a
            // gap between the two.
            BarSurface(brand: brand)
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: brand.radii.sheet,
                    topTrailingRadius: brand.radii.sheet,
                    style: .continuous
                ))
                .padding(.bottom, -160)
                .shadow(color: Color.black.opacity(raised ? 0.12 : 0), radius: 16, y: -6)
        }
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

private extension String {
    /// Nil for an empty or all-space string, so a missing part leaves no
    /// stray comma in a spoken label.
    var nilIfBlankSummary: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
