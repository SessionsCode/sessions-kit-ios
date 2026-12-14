#if canImport(UIKit)
import SwiftUI

/// What leads a ``BusinessBrandTitle``: the business's icon, or — on an
/// app's own pages, which belong to no business — the Sessions mark.
public enum BrandTitleMark: Sendable, Equatable {
    /// The business's icon (its initials while it has none).
    case icon(URL?, thumbHash: String? = nil)
    /// The Sessions mark (`SessionsMarkField`, still), never the calendar glyph.
    case sessions

    /// The mark at `size`, for the pill and the nav menu's head.
    @MainActor @ViewBuilder
    func view(name: String, size: CGFloat) -> some View {
        switch self {
        case .icon(let url, let thumbHash):
            Avatar(name: name, url: url, thumbHash: thumbHash, size: size, rounded: true, brandFill: true)
        case .sessions:
            // Still: the sign-in's lane reveal would replay on every tab.
            SessionsMarkField(app: .go, size: size, shape: Circle(), animated: false)
        }
    }
}

/// The business's icon and name for the top bar of its pages — never a
/// generic "Home": the mark, name and a menu chevron, the way the web's frame header carries the
/// same mark and name. Pages take it through
/// ``SwiftUI/View/businessNavTitle(_:shown:hasBackButton:barActions:namesPageInPill:onReselect:)``,
/// which places it and makes it open the business's nav (`opensMenu`).
///
/// The home page's profile header carries the same mark and name large, so
/// there the pill stays out of the bar until they scroll under it
/// (``SwiftUI/View/businessBarTitleReveal(_:)``, driven by
/// `HomeBlocksView.heroIdentity`).
public struct BusinessBrandTitle: View {
    @Environment(\.brandTheme) private var brand
    let name: String
    let mark: BrandTitleMark
    /// The name (and `subtitle`) beside the mark. Off, the pill is the mark
    /// alone — an app's own page while its large title still names it — and
    /// the words come in beside it when turned on.
    let showsName: Bool
    let maxWidth: CGFloat?
    let opensMenu: Bool
    /// A second line under the name: the page's own name, once its large
    /// title has scrolled away.
    let subtitle: String?
    let action: (@MainActor () -> Void)?

    /// `maxWidth` caps the whole pill: past it the name truncates, so the
    /// bar's own buttons never fold into an overflow menu on a narrow phone.
    public init(
        name: String,
        iconURL: URL?,
        iconThumbHash: String? = nil,
        maxWidth: CGFloat? = nil,
        opensMenu: Bool = false,
        subtitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.init(
            name: name,
            mark: .icon(iconURL, thumbHash: iconThumbHash),
            maxWidth: maxWidth,
            opensMenu: opensMenu,
            subtitle: subtitle,
            action: action
        )
    }

    public init(
        name: String,
        mark: BrandTitleMark,
        showsName: Bool = true,
        maxWidth: CGFloat? = nil,
        opensMenu: Bool = false,
        subtitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.name = name
        self.mark = mark
        self.showsName = showsName
        self.maxWidth = maxWidth
        self.opensMenu = opensMenu
        self.subtitle = subtitle
        self.action = action
    }

    public var body: some View {
        if let action {
            // A control, not a heading: the page's own title is its heading.
            Button(action: action) { pill }
                .buttonStyle(BrandTitlePressStyle())
                .accessibilityHint(opensMenu ? L10n.string(mark == .sessions ? "sessionsNav.hint" : "businessNav.hint") : "")
        } else {
            pill
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The mark and its gap: what the name can't use.
    private static let chromeWidth: CGFloat = 28 + SessionsSpacing.sm

    /// The menu chevron and its gap, when the pill opens the business's nav.
    private var chevronWidth: CGFloat { opensMenu ? 6 + 10 : 0 }

    private var pill: some View {
        HStack(spacing: SessionsSpacing.sm) {
            mark.view(name: name, size: 28)
                .accessibilityHidden(true)
            if showsName {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name)
                        .font(subtitle == nil ? SessionsTypography.rowTitleStrong : .subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            // Rises in from under the name through a blur as the
                            // page's heading leaves the screen, and fades back
                            // out as it returns.
                            .transition(AnyTransition.asymmetric(
                                insertion: AnyTransition.push(from: .bottom).combined(with: AnyTransition(.blurReplace(.downUp))),
                                removal: AnyTransition.opacity.combined(with: AnyTransition(.blurReplace(.upUp)))
                            ))
                    }
                }
                .modifier(CappedIdealWidth(cap: maxWidth.map { max(48, $0 - Self.chromeWidth - chevronWidth) }))
                // Grows out of the mark's trailing edge through a blur as the
                // page's large title goes under the bar, and folds back into it
                // as the title returns.
                .transition(AnyTransition.asymmetric(
                    insertion: AnyTransition.scale(scale: 0.86, anchor: .leading)
                        .combined(with: .opacity)
                        .combined(with: AnyTransition(.blurReplace)),
                    removal: AnyTransition.scale(scale: 0.9, anchor: .leading).combined(with: .opacity)
                ))
            }
            if opensMenu && showsName {
                // It opens the business's pages: say so, as a menu button does.
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, -2)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        // The mark alone is still a full-size target.
        .frame(minWidth: 44, alignment: .leading)
        // No capsule around it: the mark, the name and the menu chevron
        // read as a control on the bar's own backdrop, and the bar keeps
        // the room a capsule's padding would take.
        .padding(.vertical, 2)
        .frame(minHeight: 44)
        // A bar item: it stops growing at the largest standard size, and a
        // long press shows it whole, as the system's bar items do.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // A toolbar item is offered only its ideal width when it doesn't ask
        // for more: without this the bar keeps the mark and drops the name.
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        // The mark alone still says whose bar it is: the app's, on its own
        // pages (whose words, once in, are the page's name).
        .accessibilityLabel(showsName ? Text(subtitle.map { "\(name), \($0)" } ?? name) : Text(mark == .sessions ? "Sessions" : name))
        .accessibilityShowsLargeContentViewer {
            Label(subtitle.map { "\(name), \($0)" } ?? name, systemImage: mark == .sessions ? "app" : "building.2")
        }
    }
}

/// The pill gives under the finger: a small press-in with a quick spring
/// back, the way the bar's own glass buttons answer a touch.
private struct BrandTitlePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .sessionsAnimation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

public extension View {
    /// Brings the bar's ``BusinessBrandTitle`` in once the cover's own mark
    /// and name have scrolled under the bar, and takes it out again when
    /// they come back: it blurs and grows in from the bar's leading edge
    /// rather than popping. While hidden it takes no touches and VoiceOver
    /// skips it (the cover's name is the page's heading then).
    func businessBarTitleReveal(_ shown: Bool) -> some View {
        modifier(BusinessBarTitleReveal(shown: shown))
    }
}

private struct BusinessBarTitleReveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let shown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .blur(radius: shown || reduceMotion ? 0 : 6)
            .scaleEffect(shown || reduceMotion ? 1 : 0.82, anchor: .leading)
            .offset(y: shown || reduceMotion ? 0 : 6)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            // Quick, so it lands as the header's name goes under the bar.
            .sessionsAnimation(.spring(response: 0.26, dampingFraction: 0.86), value: shown)
    }
}

/// Proposes the child the smaller of its ideal width and `cap`, so a toolbar
/// item (offered only its ideal width) still truncates past the cap. A
/// `.frame(maxWidth:)` would report the capped size but lay the text out at
/// its full ideal width under `.fixedSize`.
private struct CappedIdealWidth: ViewModifier {
    let cap: CGFloat?

    func body(content: Content) -> some View {
        if let cap {
            CappedWidthLayout(cap: cap) { content }
        } else {
            content
        }
    }
}

private struct CappedWidthLayout: Layout {
    let cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(.unspecified)
        let width = min(ideal.width, proposal.width ?? .infinity, cap)
        return child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

public extension View {
    /// The business home's bar over its cover: the brand's own background
    /// colour laid behind the navigation bar, strongest at the top and fading
    /// into the photo, so the bar's glass picks up the brand and its buttons
    /// keep their contrast on any cover — a full bar that still lets the
    /// cover run under it. The brand pill comes from `businessNavTitle`.
    ///
    /// `covered` is whether the page's cover is still under the bar (its
    /// mark and name not yet scrolled away): the cover then runs clean up
    /// to the status bar, with only a soft wash behind the clock, and the
    /// full backdrop (and the system's scroll-edge blur) comes in with the
    /// bar's brand pill.
    func businessHomeBarBackdrop(covered: Bool = false) -> some View {
        modifier(BusinessHomeBarBackdrop(covered: covered))
    }
}

private struct BusinessHomeBarBackdrop: ViewModifier {
    @Environment(\.brandTheme) private var brand
    let covered: Bool

    func body(content: Content) -> some View {
        content
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .scrollEdgeEffectHidden(covered, for: .top)
            .overlay(alignment: .top) {
                GeometryReader { proxy in
                    // Over the cover, just the status bar's strip (about
                    // half the bars' height), so the clock reads on any
                    // photo; the whole bar and a little more once the page
                    // scrolls under it.
                    let height = covered ? proxy.safeAreaInsets.top * 0.55 : proxy.safeAreaInsets.top + 28
                    LinearGradient(
                        stops: [
                            .init(color: brand.surfaceSecondaryBackground.opacity(0.92), location: 0),
                            .init(color: brand.surfaceSecondaryBackground.opacity(0.78), location: 0.6),
                            .init(color: brand.surfaceSecondaryBackground.opacity(0), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: height)
                    .opacity(covered ? 0.75 : 1)
                    .ignoresSafeArea(edges: .top)
                }
                .sessionsAnimation(.smooth(duration: 0.3), value: covered)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
#endif
