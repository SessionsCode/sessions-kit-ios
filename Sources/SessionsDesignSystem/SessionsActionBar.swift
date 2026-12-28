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
    private let summary: Summary
    private let action: Action
    private let showsHairline: Bool
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsBarHairline) private var hairline
    @Environment(\.sessionsSummaryFolded) private var summaryFolded

    public init(
        showsHairline: Bool = true,
        @ViewBuilder summary: () -> Summary,
        @ViewBuilder action: () -> Action
    ) {
        self.summary = summary()
        self.action = action()
        self.showsHairline = showsHairline
    }

    public var body: some View {
        // Under a risen summary tray the summary has folded to a chevron of
        // no height, standing in the bar's top padding: no spacing under it,
        // so the action sits right under the tray's last line.
        VStack(spacing: summaryFolded ? 0 : SessionsSpacing.md) {
            // A bar with nothing to sum up holds just its button.
            if Summary.self != EmptyView.self {
                VStack(spacing: SessionsSpacing.xs) {
                    summary
                }
            }
            action
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.top, SessionsSpacing.md)
        .padding(.bottom, SessionsSpacing.sm)
        .frame(maxWidth: .infinity)
        .background {
            // The bar material, tinted with the page's surface under a
            // business's brand, so the bar reads as the branded page's own
            // rather than a grey system strip.
            ZStack {
                Rectangle().fill(.bar)
                if !brand.isSessionsOwn {
                    brand.surfaceSecondaryBackground.opacity(0.85)
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            if showsHairline {
                Rectangle()
                    .fill(hairline ?? Color.sessionsSeparator)
                    .frame(height: 0.5)
            }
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

    /// True while a summary tray stands risen on this bar, its
    /// ``SessionsSummaryToggle`` folded to a chevron that takes no height:
    /// set by the tray, read by ``SessionsActionBar``.
    @Entry internal var sessionsSummaryFolded: Bool = false
}

public extension SessionsActionBar where Summary == EmptyView {
    /// A bar holding only its button: a page's pinned primary action with
    /// no total to show above it.
    init(showsHairline: Bool = true, @ViewBuilder action: () -> Action) {
        self.init(showsHairline: showsHairline, summary: { EmptyView() }, action: action)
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
