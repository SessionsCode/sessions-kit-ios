import SwiftUI

/// The bar pinned under a checkout form, holding what it costs and the button
/// that commits to it.
///
/// It draws its own hairline along the top edge. Without one, a translucent
/// bar over a scrolling form has no boundary: content slides under it and is
/// cut through the middle of a glyph, which reads as a rendering fault rather
/// than as one surface passing behind another. A step meter drawn along that
/// edge takes the hairline's place (`showsHairline: false`).
public struct SessionsActionBar<Summary: View, Action: View>: View {
    /// Where the summary stands against the action.
    public enum Layout: Sendable {
        /// The summary over a full-width action: every checkout's bar.
        case stacked
        /// The summary beside an action at its natural width; at the
        /// largest text sizes it stacks.
        case beside
    }

    private let summary: Summary
    private let action: Action
    private let showsHairline: Bool
    private let layout: Layout
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsBarHairline) private var hairline
    @Environment(\.sessionsSummaryTrayProgress) private var trayProgress
    @Environment(\.sessionsSummaryTraySlot) private var traySlot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        showsHairline: Bool = true,
        layout: Layout = .stacked,
        @ViewBuilder summary: () -> Summary,
        @ViewBuilder action: () -> Action
    ) {
        self.summary = summary()
        self.action = action()
        self.showsHairline = showsHairline
        self.layout = layout
    }

    private var hasSummary: Bool { Summary.self != EmptyView.self }

    /// 0 at rest, 1 grown into the summary tray's lines.
    private var progress: CGFloat { traySlot == nil ? 0 : (trayProgress ?? 0) }

    public var body: some View {
        Group {
            if layout == .beside, hasSummary, !typeSize.isAccessibilitySize {
                // The summary's lines above, the header beside the action
                // under them.
                VStack(spacing: 0) {
                    trayBody(underHeader: false)
                    HStack(spacing: SessionsSpacing.md) {
                        header
                        action.layoutPriority(1)
                    }
                    .padding(.top, progress > 0 ? SessionsSpacing.sm : 0)
                }
            } else {
                // A grown bar's header rides its top edge, the summary's
                // lines between it and the action.
                VStack(spacing: 0) {
                    if hasSummary {
                        header
                    }
                    trayBody(underHeader: hasSummary)
                    action
                        .padding(.top, hasSummary ? SessionsSpacing.md : 0)
                }
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.top, SessionsSpacing.md)
        .padding(.bottom, SessionsSpacing.sm)
        .frame(maxWidth: .infinity)
        .background {
            // The bar material, tinted with the page's surface under a
            // business's brand, so the bar reads as the branded page's own
            // rather than a grey system strip.
            SummaryBarSurface(brand: brand, progress: progress)
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            // Gone as the bar grows (it is one surface with its summary),
            // unless the app sets its own, which stays.
            if showsHairline {
                Rectangle()
                    .fill(hairline ?? Color.sessionsSeparator)
                    .frame(height: 0.5)
                    .opacity(hairline == nil ? Double(1 - min(max(progress, 0), 1)) : 1)
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        // While the summary's lines scroll, the bar's own drag leaves them
        // to it and the header alone carries the bar.
        VStack(spacing: SessionsSpacing.xs) {
            summary
        }
        .summaryTrayPan(
            isEnabled: traySlot?.overflows.wrappedValue == true,
            allowsDownward: traySlot?.open == true,
            onChanged: { traySlot?.onDrag($0) },
            onEnded: { traySlot?.onRelease($0, $1) }
        )
    }

    @ViewBuilder
    private func trayBody(underHeader: Bool) -> some View {
        if let traySlot {
            SummaryTrayBody(progress: progress, slot: traySlot, reduceMotion: reduceMotion, underHeader: underHeader)
        }
    }
}

public extension EnvironmentValues {
    /// The hairline along the top of a pinned bar (``SessionsActionBar`` and
    /// the summary tray's bar), when an app wants it stronger than the system
    /// separator. Set, it also stays on the summary tray's bar while the tray
    /// is up, so the action always sits under a line. Nil keeps
    /// `Color.sessionsSeparator`, hidden under a raised tray. The staff app
    /// sets it: its sheets are dark, where the system separator barely shows.
    @Entry var sessionsBarHairline: Color? = nil
}

public extension SessionsActionBar where Summary == EmptyView {
    /// A bar holding only its button: a page's pinned primary action with
    /// no total to show above it.
    init(showsHairline: Bool = true, @ViewBuilder action: () -> Action) {
        self.init(showsHairline: showsHairline, layout: .stacked, summary: { EmptyView() }, action: action)
    }
}

/// One line in a ``SessionsActionBar``'s summary.
///
/// `total` is the number someone is about to agree to pay, so it is set in the
/// same rounded numeric face the app uses for every other figure that matters,
/// at a size that wins against the button below it. The adjustments above it —
/// tax, tip, a discount — stay quiet: they explain the total, they are not the
/// thing being decided.
public struct SessionsSummaryRow: View {
    public enum Emphasis: Sendable {
        case adjustment
        case total
    }

    @Environment(\.brandTheme) private var brand

    private let label: String
    private let value: String
    private let emphasis: Emphasis

    public init(_ label: String, value: String, emphasis: Emphasis = .adjustment) {
        self.label = label
        self.value = value
        self.emphasis = emphasis
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(isTotal ? SessionsTypography.rowTitle : SessionsTypography.rowSubtitle)
                .foregroundStyle(isTotal ? brand.surfacePrimaryText : Color.sessionsSubduedText)
            Spacer(minLength: SessionsSpacing.sm)
            Text(value)
                .font(isTotal ? SessionsTypography.numberMedium : SessionsTypography.rowSubtitle)
                .foregroundStyle(isTotal ? brand.surfacePrimaryText : Color.sessionsSubduedText)
                // Keeps a total that changes as the form fills — a tip, a
                // discount code, tax arriving with the preview — from snapping
                // between values.
                .contentTransition(.numericText())
                // The amount never breaks or truncates; a long label wraps
                // beside it instead (the web summary's rule too).
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var isTotal: Bool { emphasis == .total }
}
