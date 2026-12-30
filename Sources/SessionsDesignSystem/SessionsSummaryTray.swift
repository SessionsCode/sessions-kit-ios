import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// A checkout's bottom bar that grows into its order summary: one surface,
/// never a panel over the bar. The short row — what is being bought, with a
/// chevron, over one quiet line — is the header at the surface's top; a tap
/// (or a drag up) grows the bar upward, the header riding its top edge, the
/// title crossing over into "Summary" with a held place's countdown moving
/// up after it, and the summary's lines growing in between the header and
/// the action. The action (Pay) says the amount; the bar never repeats it.
/// The web's `CheckoutBarSummary` / `BarTray`.
///
/// Nothing dims, and the content above stays in reach. The header again, or
/// a drag down, puts it away. A finger on the bar carries it 1:1, and on
/// letting go it settles open or away by where it was headed (past halfway,
/// or flicked); a pull past open gives less and less. The grown bar rounds
/// its top corners and lifts on a soft shadow. Its lines scroll only when
/// they are taller than their room. Under Reduce Motion it only fades.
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
///         // The itemization, ending before the amount due.
///     } action: {
///         Button { pay() } label: {
///             SessionsAmountButtonLabel(verb: "Pay", amount: "$59.00", spokenLabel: "Pay $59.00")
///         }
///         .buttonStyle(.sessions(.primary, fullWidth: false))
///     }
/// ```
public extension View {
    /// - Parameters:
    ///   - isPresented: Whether the bar has grown into the summary.
    ///   - isBarShown: False while the sheet has no summary to show: the bar
    ///     leaves (a sheet whose other states pin a plain button of their
    ///     own puts that in its own inset).
    ///   - title: The item's name, on one line beside a small chevron; it
    ///     crosses over into "Summary" while the bar is grown.
    ///   - detail: A second, quiet line, only when it adds something: the
    ///     place count, "1 spot held for you".
    ///   - isEnabled: False when there is nothing to itemize yet: the header
    ///     still names the item, without its chevron, and doesn't open.
    ///   - accessibilityHint: What a tap on the header does.
    ///   - trayLabel: Names the summary for VoiceOver ("Order summary");
    ///     not drawn.
    ///   - tray: The itemization.
    ///   - action: The bar's trailing action, at its natural width, beside
    ///     the header.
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
        sessionsSummaryTray(
            isPresented: isPresented,
            isBarShown: isBarShown,
            isEnabled: isEnabled,
            trayLabel: trayLabel,
            tray: tray
        ) {
            SessionsActionBar(layout: .beside) {
                SessionsSummaryToggle(
                    title,
                    detail: detail,
                    isPresented: isPresented,
                    isEnabled: isEnabled,
                    accessibilityHint: accessibilityHint
                )
            } action: {
                action()
            }
        }
    }
}

public extension View {
    /// The same growing bar, drawn by the caller: a ``SessionsActionBar``
    /// whose summary is a ``SessionsSummaryToggle``. The bar picks the
    /// summary up from here and grows into it between its header and its
    /// action, as one surface.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the bar has grown into the summary.
    ///   - isBarShown: False while there is no bar: nothing is inset.
    ///   - isEnabled: False when there is nothing to itemize.
    ///   - isBusy: True while the checkout is being made: a progress line
    ///     sweeps end to end along the bar's top edge. Keep it false while
    ///     Stripe's own sheet stands over the checkout.
    ///   - tucksUnderKeyboard: While the keyboard is up and the summary put
    ///     away, the bar sinks under the keyboard, as the web's fixed bar
    ///     does, rather than riding up over a form being typed in. Off by
    ///     default, so a checkout's Pay stays in reach while typing; on for a
    ///     sheet whose fields are a party's names, not what Pay needs.
    ///   - trayLabel: Names the summary for VoiceOver.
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

/// The header of a checkout's bar: what the order is ("Evening Flow", "3
/// spots") with the chevron beside it, and an optional quiet line under it
/// ("◔ 6 min · 3 spots"). While the bar is grown into the summary its title
/// crosses over into "Summary" — a crossfade, its width gliding so the
/// chevron travels — and a held place's countdown moves up after the
/// chevron ("Summary ⌄ ◔ 6 min"), the quiet line folding away (or keeping
/// only "3 spots"). A `value` ("$59.00", "1 credit") stands at the trailing
/// edge only beside a button that says no amount (Continue); beside Pay the
/// button says it. Put it in a ``SessionsActionBar``'s summary under
/// ``sessionsSummaryTray(isPresented:isBarShown:isEnabled:isBusy:tucksUnderKeyboard:trayLabel:tray:bar:)``.
public struct SessionsSummaryToggle<Accessory: View>: View {
    private let label: String
    private let detail: String?
    private let detailAccessory: Accessory?
    private let value: String?
    @Binding private var isPresented: Bool
    private let isEnabled: Bool
    private let accessibilityHint: String?
    private let spokenLabel: String?
    private let isValuePending: Bool

    @Environment(\.sessionsSummaryTrayProgress) private var trayProgress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - label: What is being bought (the class's name), or what the places are.
    ///   - detail: A quieter line under it, as the web's bar has: "3 spots".
    ///   - value: The amount, never truncated — only beside a button that
    ///     doesn't say it (Continue). Nil beside Pay.
    ///   - isPresented: Whether the bar has grown into the summary.
    ///   - isEnabled: False when there is nothing to itemize: no chevron, no press.
    ///   - accessibilityHint: What a tap does ("Shows the order summary").
    ///   - detailAccessory: What leads the quiet line, before `detail`: a
    ///     hold's ring and time ("◔ 6 min · 3 spots"). It moves up after the
    ///     chevron while the bar is grown. Nil for nothing.
    ///   - spokenLabel: What VoiceOver says in place of label, detail and
    ///     value read in screen order. Nil reads the row as drawn.
    ///   - isValuePending: The amount isn't priced yet: `value` is a
    ///     stand-in of the same shape, drawn as a placeholder of its size.
    public init(
        _ label: String,
        detail: String? = nil,
        value: String? = nil,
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

    private var open: Bool { isPresented && isEnabled }

    public var body: some View {
        Button { isPresented.toggle() } label: {
            SummaryHeader(
                progress: isEnabled ? (trayProgress ?? (isPresented ? 1 : 0)) : 0,
                open: open,
                reduceMotion: reduceMotion,
                stacksValue: typeSize.isAccessibilitySize,
                title: label,
                openTitle: L10n.string("summaryTray.summary"),
                detail: detail,
                accessory: detailAccessory,
                value: value,
                isValuePending: isValuePending,
                showsChevron: isEnabled
            )
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            // The whole width of the row is the press.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityElement(children: .combine)
        .modifier(SpokenLabel(text: spokenLabel))
        .accessibilityValue(isEnabled ? Text(open ? L10n.string("summaryTray.expanded") : L10n.string("summaryTray.collapsed")) : Text(""))
        .accessibilityHint(isEnabled ? accessibilityHint.map { Text($0) } ?? Text("") : Text(""))
    }
}

public extension SessionsSummaryToggle where Accessory == EmptyView {
    /// A header with nothing leading its quiet line.
    init(
        _ label: String,
        detail: String? = nil,
        value: String? = nil,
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

/// The header's drawing, every part of it following one `progress` (0 at
/// rest, 1 grown) so a tap's animation and a finger's drag move them all
/// together: the title's crossing, the chevron's turn, the countdown's move.
struct SummaryHeader<Accessory: View>: View, Animatable {
    var progress: CGFloat
    /// Grown, for VoiceOver: which title and which countdown are read.
    let open: Bool
    let reduceMotion: Bool
    /// At accessibility text sizes the amount goes under the title.
    let stacksValue: Bool
    let title: String
    let openTitle: String
    let detail: String?
    let accessory: Accessory?
    let value: String?
    let isValuePending: Bool
    let showsChevron: Bool

    @Environment(\.brandTheme) private var brand

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// 0…1, a drag's pull past open aside.
    private var p: CGFloat { min(max(progress, 0), 1) }

    /// Under Reduce Motion nothing travels: what moves snaps at halfway and
    /// only the fades follow `progress`.
    private var travel: CGFloat { reduceMotion ? (p >= 0.5 ? 1 : 0) : p }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stacksValue {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    titleLine
                    amount.lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.md) {
                    titleLine
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // The amount never breaks or truncates.
                    amount.fixedSize()
                }
            }
            quietLine
        }
    }

    /// The title crossing over into "Summary", the chevron, and — grown —
    /// the hold's countdown after it.
    private var titleLine: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.xs) {
            SummaryTitleSwap(progress: travel) {
                Text(title)
                    .opacity(Double(min(max(1 - p * 2, 0), 1)))
                    .offset(y: reduceMotion ? 0 : -4 * p)
                    .accessibilityHidden(open)
                Text(openTitle)
                    .opacity(Double(min(max(p * 2 - 1, 0), 1)))
                    .offset(y: reduceMotion ? 0 : 4 * (1 - p))
                    .accessibilityHidden(!open)
            }
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(brand.surfacePrimaryText)
            .lineLimit(1)
            .clipped()
            if showsChevron {
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    .rotationEffect(.degrees(180 * travel))
                    .accessibilityHidden(true)
            }
            if let accessory {
                SummaryReveal(axis: .horizontal, fraction: travel) {
                    accessory
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .padding(.leading, 2)
                        .fixedSize()
                }
                .clipped()
                .opacity(Double(min(max((p - 0.3) / 0.6, 0), 1)))
                .accessibilityHidden(!open)
            }
        }
    }

    @ViewBuilder
    private var amount: some View {
        if let value {
            Text(value)
                .font(SessionsTypography.numberMedium)
                .foregroundStyle(brand.surfacePrimaryText)
                .contentTransition(.numericText())
                .redacted(reason: isValuePending ? .placeholder : [])
        }
    }

    /// "◔ 6 min · 3 spots". Grown, the countdown has moved up: the line
    /// folds away when it said only that, else keeps "3 spots".
    @ViewBuilder
    private var quietLine: some View {
        if accessory != nil || detail != nil {
            let folds = detail == nil
            SummaryReveal(axis: .vertical, fraction: folds ? 1 - travel : 1) {
                HStack(alignment: .center, spacing: SessionsSpacing.xs) {
                    if let accessory {
                        SummaryReveal(axis: .horizontal, fraction: folds ? 1 : 1 - travel) {
                            HStack(spacing: SessionsSpacing.xs) {
                                accessory
                                if detail != nil {
                                    Text(verbatim: "·").accessibilityHidden(true)
                                }
                            }
                            .fixedSize()
                        }
                        .clipped()
                        .opacity(Double(min(max(1 - p * 2, 0), 1)))
                        .accessibilityHidden(open)
                    }
                    if let detail {
                        Text(detail)
                            .lineLimit(accessory == nil ? 2 : 1)
                    }
                }
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .padding(.top, 2)
            }
            .clipped()
            .opacity(folds ? Double(min(max(1 - p * 2, 0), 1)) : 1)
        }
    }
}

/// Two titles in one cell — the bar's own and "Summary" — whose width
/// glides between theirs as `progress` runs, so what follows travels rather
/// than jumping. Mid-crossing each title is laid out at its full width and
/// the cell clips it, so it fades clipped and never flashes an ellipsis; at
/// rest a title wider than the room truncates. Clip it where it's used.
struct SummaryTitleSwap: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func ideals(_ subviews: Subviews) -> (CGSize, CGSize) {
        let closed = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        let open = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        return (closed, open)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (closed, open) = ideals(subviews)
        let p = min(max(progress, 0), 1)
        let width = closed.width + (open.width - closed.width) * p
        let height = max(closed.height, open.height)
        guard let available = proposal.width else { return CGSize(width: width.rounded(.up), height: height) }
        return CGSize(width: min(available, width.rounded(.up)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (closed, open) = ideals(subviews)
        for (index, subview) in subviews.enumerated() {
            let ideal = index == 0 ? closed : open
            // At rest the shown title fits the cell, truncating if it must;
            // on the way it keeps its full width and is clipped.
            let atRest = index == 0 ? progress <= 0 : progress >= 1
            let width = atRest ? min(ideal.width, bounds.width) : ideal.width
            subview.place(
                at: CGPoint(x: bounds.minX, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard let first = subviews.first else { return nil }
        let dimensions = first.dimensions(in: ProposedViewSize(width: bounds.width, height: bounds.height))
        return bounds.minY + (bounds.height - dimensions.height) / 2 + dimensions[guide]
    }
}

/// Its one subview at its natural size, showing `fraction` of it along one
/// axis — the summary's lines opening, the countdown moving in. Clip it
/// where it's used. The subview keeps its full size, so it can be measured.
struct SummaryReveal: Layout {
    var axis: Axis
    var fraction: CGFloat

    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    private func natural(_ subviews: Subviews, _ proposal: ProposedViewSize) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        switch axis {
        case .horizontal: return subview.sizeThatFits(.unspecified)
        case .vertical: return subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = natural(subviews, proposal)
        let f = max(fraction, 0)
        switch axis {
        case .horizontal: return CGSize(width: size.width * min(f, 1), height: size.height)
        case .vertical: return CGSize(width: proposal.width ?? size.width, height: size.height * f)
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let size = natural(subviews, ProposedViewSize(width: bounds.width, height: nil))
        switch axis {
        case .horizontal:
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
        case .vertical:
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: size.height))
        }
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

/// What a bar under ``sessionsSummaryTray(isPresented:isBarShown:isEnabled:isBusy:tucksUnderKeyboard:trayLabel:tray:bar:)``
/// grows into, handed to its ``SessionsActionBar`` through the environment.
struct SummaryTraySlot {
    /// Up and settled, for VoiceOver and the press.
    var open: Bool
    var label: String?
    /// The most the lines may take before they scroll.
    var maxHeight: CGFloat
    var content: AnyView
    /// The lines' natural height, measured, for the drag.
    var measure: (CGFloat) -> Void
    /// Whether the lines scroll: the bar's own drag then leaves them to it,
    /// and only the header carries the bar.
    var overflows: Binding<Bool>
    var onDrag: (CGFloat) -> Void
    var onRelease: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    /// Puts the summary away from within (VoiceOver's escape).
    var close: () -> Void
}

extension EnvironmentValues {
    /// How far the bar has grown into its summary: 0 at rest, 1 grown, past
    /// 1 under a finger pulling past open. Nil outside a summary tray.
    @Entry var sessionsSummaryTrayProgress: CGFloat? = nil
    @Entry var sessionsSummaryTraySlot: SummaryTraySlot? = nil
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
    @Environment(\.brandTheme) private var brand
    @State private var contentHeight: CGFloat = 600
    /// How far a finger has moved the bar from where it stands, while one is on it.
    @State private var drag: CGFloat?
    /// The summary's natural height, measured, for how far is far enough.
    @State private var trayHeight: CGFloat = 0
    @State private var overflows = false

    private var open: Bool { isPresented && isEnabled && isBarShown }

    /// 0 at rest, 1 grown, and wherever a finger has it in between; pulled
    /// past open it gives, as a sheet does.
    private var progress: CGFloat {
        let base: CGFloat = open ? 1 : 0
        guard let drag, trayHeight > 0 else { return base }
        let at = base - drag / trayHeight
        if at > 1 { return 1 + SummaryTrayMotion.rubberBand((at - 1) * trayHeight) / trayHeight }
        return max(0, at)
    }

    func body(content: Content) -> some View {
        content
            // No dimming and no catch layer: the sheet stays in reach with
            // the bar grown, for a finger and VoiceOver.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isBarShown {
                    bar()
                        .environment(\.sessionsSummaryTrayProgress, isEnabled ? progress : 0)
                        .environment(\.sessionsSummaryTraySlot, isEnabled ? slot : nil)
                        .overlay(alignment: .top) {
                            // The checkout's progress, end to end along the
                            // bar's top edge, inside its rounded corners.
                            if isBusy {
                                SummaryTrayProgress()
                                    .padding(.horizontal, cornerInset * min(max(progress, 0), 1))
                                    .transition(.opacity)
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: isBusy)
                        .summaryTrayDrag(isPresented: $isPresented, drag: $drag, trayHeight: trayHeight, isEnabled: isEnabled && !overflows)
                        .summaryBarTucksUnderKeyboard(tucksUnderKeyboard && !open && drag == nil)
                }
            }
            .animation(SummaryTrayMotion.animation(open: open, reduceMotion: reduceMotion), value: open)
            .onChange(of: isEnabled && isBarShown) { _, enabled in
                if !enabled { isPresented = false }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: open) { _, now in now }
    }

    private var slot: SummaryTraySlot {
        SummaryTraySlot(
            open: open,
            label: trayLabel,
            maxHeight: max(160, contentHeight * 0.7),
            content: AnyView(tray()),
            measure: { height in
                if abs(height - trayHeight) > 0.5 { trayHeight = height }
            },
            overflows: $overflows,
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
                    trayHeight: max(trayHeight, 1),
                    isPresented: $isPresented,
                    drag: $drag,
                    reduceMotion: reduceMotion
                )
            },
            close: { isPresented = false }
        )
    }

    /// How far in from each side the grown bar's rounded top corner is, at
    /// the progress line's middle.
    private var cornerInset: CGFloat {
        let r = brand.radii.sheet
        let y = SummaryTrayProgress.height / 2
        guard r > y else { return 0 }
        return r - (r * r - (r - y) * (r - y)).squareRoot()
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
    /// A tap: the design system's overlay curves, as the web's bar grows —
    /// decelerating into place on the way up, accelerating away on the way
    /// down. A finger letting go carries its speed into a spring instead.
    static func animation(open: Bool, reduceMotion: Bool, velocity: CGFloat = 0) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.12) }
        if velocity != 0 {
            return .interpolatingSpring(duration: open ? 0.32 : 0.26, bounce: 0, initialVelocity: velocity)
        }
        return open ? SessionsMotion.trayRise : SessionsMotion.trayFall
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

extension View {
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
    /// The bar growing into its summary: decelerating into place, on the
    /// motion tokens the web's overlays use (280ms).
    static let trayRise = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.28)
    /// The bar settling back: accelerating away (220ms).
    static let trayFall = Animation.timingCurve(0.4, 0, 1, 1, duration: 0.22)
}

/// The summary's lines inside the bar, between its header and its action:
/// they open to their natural height as `progress` runs, fading in once the
/// bar has made room for them. Only lines taller than their room scroll.
struct SummaryTrayBody: View, Animatable {
    var progress: CGFloat
    let slot: SummaryTraySlot
    let reduceMotion: Bool
    /// The bar's header stands above them: room between the two.
    let underHeader: Bool

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    @State private var contentHeight: CGFloat = 0
    @AccessibilityFocusState private var focused: Bool

    private var p: CGFloat { min(max(progress, 0), 1) }

    var body: some View {
        SummaryReveal(axis: .vertical, fraction: reduceMotion ? (progress > 0 ? 1 : 0) : max(progress, 0)) {
            ScrollView {
                slot.content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollDisabled(!slot.overflows.wrappedValue)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight > 0 ? min(contentHeight, slot.maxHeight) : slot.maxHeight)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height > geometry.containerSize.height + 0.5
            } action: { _, now in
                slot.overflows.wrappedValue = now
            }
            .padding(.top, underHeader ? SessionsSpacing.sm : SessionsSpacing.md)
            // The lines come in after the bar has made room, rising a touch.
            .opacity(Double(reduceMotion ? p : min(max((p - 0.35) / 0.5, 0), 1)))
            .offset(y: reduceMotion ? 0 : 8 * (1 - p))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { slot.measure($0) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(slot.label.map { Text($0) } ?? Text(""))
            .accessibilityAction(.escape) { slot.close() }
            .accessibilityFocused($focused)
            .accessibilityHidden(!slot.open)
            .allowsHitTesting(slot.open)
        }
        .clipped()
        .onChange(of: slot.open) { _, now in
            // VoiceOver follows the summary in as it opens.
            if now { focused = true }
        }
    }
}

/// The bar's surface: its material, tinted with the page's surface under a
/// business's brand; grown, its top corners round and it lifts on a soft
/// shadow, as the web's bar does.
struct SummaryBarSurface: View {
    let brand: BrandTheme
    /// 0 at rest, 1 grown.
    let progress: CGFloat

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack {
            Rectangle().fill(.bar)
            if !brand.isSessionsOwn {
                brand.surfaceSecondaryBackground.opacity(0.85)
            }
        }
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: brand.radii.sheet * p,
            topTrailingRadius: brand.radii.sheet * p,
            style: .continuous
        ))
        .shadow(color: Color.black.opacity(0.12 * p), radius: 16, y: -6)
    }
}
