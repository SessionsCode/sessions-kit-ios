#if canImport(UIKit)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Title + optional subtitle shown at the top of each card, under its grabber.
public struct SheetCarouselHeader: Sendable {
    public var title: String
    public var subtitle: String?

    public init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    /// Just the grabber — for a card whose body opens on its own heading
    /// (ScoreKeep's match summary hero), where a title strip would repeat it.
    public static let grabberOnly = SheetCarouselHeader(title: "")

    var showsTitle: Bool { !title.isEmpty }
}

/// App-wide presenter for a ``SheetCarousel``. Hoist it above the `TabView` (as an
/// `@State` + `.environment(...)`) so the carousel overlay can cover the whole
/// screen (incl. the tab bar) and run its own layered animation, rather than
/// riding a system sheet.
@MainActor
@Observable
public final class SheetCarouselPresenter<Item: Identifiable & Hashable> where Item.ID: Hashable {
    public struct Presentation: Identifiable {
        public let items: [Item]
        public let initialSelection: Item.ID
        public var id: Item.ID { initialSelection }
    }

    public var current: Presentation?
    /// The item currently centred in the carousel. Read after dismissal to scroll
    /// the backing list back to roughly that row.
    public var lastViewedSelection: Item.ID?

    public init() {}

    public func present(items: [Item], selection: Item.ID) {
        lastViewedSelection = selection
        current = Presentation(items: items, initialSelection: selection)
    }

    public func dismiss() {
        current = nil
    }
}

/// Apple Sports–style detail presentation, generic over the item type and the
/// card body. Unlike a system sheet — where the chrome, dimming, and content all
/// translate up together — this is a custom overlay with two independently
/// animated layers:
///
///  1. a dimmed backdrop that *fades* in over the still-visible app behind, and
///  2. the horizontally-paged cards, which *slide* up from the bottom; off-centre
///     neighbours sit lower + dimmer and animate up into place.
///
/// Each card carries its own header (from ``SheetCarouselHeader``) pinned at its
/// top, in the card's surface colours, so it pages with the card and the body
/// scrolls beneath it.
///
/// Dismiss by tapping the backdrop, dragging a card's header down, or — when
/// the card body is scrolled to the top — pulling the card itself down (the card
/// body must embed a ``ScrollPullToDismiss`` probe and forward `onPull` /
/// `onPullEnded`, which the `card` builder receives).
///
/// Host it as an `.overlay` on your `TabView` (see ``SheetCarouselPresenter``) so
/// it covers the tab bar and inherits brand/colorScheme normally.
public struct SheetCarousel<Item: Identifiable & Hashable, Card: View>: View where Item.ID: Hashable {
    /// Builds the inner card body for an item. Receives the bottom safe-area inset
    /// to clear under any sticky action bar, plus the `onPull`/`onPullEnded`
    /// callbacks the body's `ScrollPullToDismiss` probe should drive.
    public typealias CardBuilder = (
        _ item: Item,
        _ bottomInset: CGFloat,
        _ onPull: @escaping (CGFloat) -> Void,
        _ onPullEnded: @escaping (CGFloat, CGFloat) -> Void
    ) -> Card

    let items: [Item]
    let initialSelection: Item.ID
    let header: (Item) -> SheetCarouselHeader
    var onSelectionChange: (Item.ID) -> Void
    let onDismiss: () -> Void
    let card: CardBuilder

    @Environment(\.brandTheme) private var brand
    @State private var selection: Item.ID?
    @State private var appeared = false
    /// Downward drag distance from a card header or body pull (drives the sheet
    /// offset).
    @State private var dragOffset: CGFloat = 0

    /// Side margin for the centred card — small, so each card is nearly full-width
    /// and only a sliver of the neighbours peeks at the edges.
    private let peek = SessionsSpacing.lg
    /// Over-scroll distance past which releasing dismisses the sheet.
    private let dismissThreshold: CGFloat = 90
    /// Gap between the status bar and the cards' top edge.
    private let topInset = SessionsSpacing.sm

    public init(
        items: [Item],
        initialSelection: Item.ID,
        header: @escaping (Item) -> SheetCarouselHeader,
        onSelectionChange: @escaping (Item.ID) -> Void = { _ in },
        onDismiss: @escaping () -> Void,
        @ViewBuilder card: @escaping CardBuilder
    ) {
        self.items = items
        self.initialSelection = initialSelection
        self.header = header
        self.onSelectionChange = onSelectionChange
        self.onDismiss = onDismiss
        self.card = card
        self._selection = State(initialValue: initialSelection)
    }

    public var body: some View {
        GeometryReader { geo in
            let offscreen = geo.size.height + geo.safeAreaInsets.bottom + 120

            ZStack(alignment: .top) {
                // 1) Independent dimmed backdrop — the app stays visible behind it,
                // and it fades rather than sliding. Tap to dismiss.
                Color.black
                    .opacity(backdropOpacity)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss(offscreen: offscreen) }

                // 2) The paged cards, sliding up from the bottom and running to the
                // bottom edge (square bottom corners).
                carousel(
                    bottomInset: geo.safeAreaInsets.bottom, offscreen: offscreen,
                    // A phone on its side: the neighbours would stand in the
                    // side safe areas as stray slabs, not a sliver of a peek.
                    peeks: geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing == 0)
                    .padding(.top, topInset)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .offset(y: appeared ? dragOffset : offscreen)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                appeared = true
            }
        }
        .onChange(of: selection) { _, new in
            if let new { onSelectionChange(new) }
        }
    }

    // MARK: Layers

    private func carousel(bottomInset: CGFloat, offscreen: CGFloat, peeks: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: SessionsSpacing.sm) {
                    ForEach(items) { item in
                        cardChrome(item, bottomInset: bottomInset, offscreen: offscreen)
                            // One card per page; with `contentMargins(peek)` this makes
                            // each card the viewport width minus the peek margins
                            // (almost full-width, small neighbour peek).
                            .containerRelativeFrame(.horizontal, count: 1, span: 1, spacing: SessionsSpacing.sm)
                            .frame(maxHeight: .infinity)
                            // Off-centre neighbours drop down and fade, animating into
                            // place as they centre. No scale — that pulls their edges
                            // inward and kills the peek at the screen sides.
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .opacity(phase.isIdentity ? 1 : peeks ? 0.55 : 0)
                                    .offset(y: phase.isIdentity ? 0 : 28)
                            }
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, peek, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection)
            .scrollIndicators(.hidden)
            // `scrollPosition(id:)` alone ignores its initial value, which left the
            // carousel on the first item rather than the one that was tapped.
            .onAppear { proxy.scrollTo(initialSelection, anchor: .center) }
        }
    }

    private func cardChrome(_ item: Item, bottomInset: CGFloat, offscreen: CGFloat) -> some View {
        let header = header(item)
        // A grabber-only header floats over the body, so a body that opens on
        // its own full-bleed heading runs edge to edge under the grabber.
        let layout = header.showsTitle ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(ZStackLayout(alignment: .top))
        return layout {
            if header.showsTitle {
                // Pinned: the header stays put while the body scrolls beneath it.
                cardHeader(header, offscreen: offscreen)
            }
            card(
                item,
                bottomInset,
                // Body pull-to-dismiss follows the finger 1:1 (the body is pinned at
                // its top by the UIScrollView bridge, so there's no double-movement).
                { dragOffset = $0 },
                { translation, velocity in
                    if translation > dismissThreshold || velocity > 800 {
                        dismiss(offscreen: offscreen)
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            dragOffset = 0
                        }
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !header.showsTitle {
                cardHeader(header, offscreen: offscreen)
            }
        }
        .background(brand.surfaceSecondaryBackground)
        // Top corners only — the bottom runs off the screen edge so there's no
        // visible rounded bottom border.
        .clipShape(topRoundedShape)
        .overlay { topRoundedShape.stroke(brand.surfacePrimaryBorder.opacity(0.6), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }

    /// Horizontal room kept for the × (and a matching gap on the other side).
    private let closeRowInset: CGFloat = 44 + SessionsSpacing.md + SessionsSpacing.xs

    /// The card's grabber, title and subtitle. The whole strip is the
    /// drag-to-dismiss handle; the title wraps rather than truncating so it
    /// still reads at accessibility text sizes. Being pinned, it stops growing
    /// at the first accessibility size, as a navigation bar does, so at AX5 it
    /// doesn't take half the card from the body (which keeps scaling).
    private func cardHeader(_ header: SheetCarouselHeader, offscreen: CGFloat) -> some View {
        VStack(spacing: SessionsSpacing.xs) {
            brand.radii.roundShape
                .fill(Color.sessionsSubduedText.opacity(0.5))
                .frame(width: 36, height: 5)
                .padding(.bottom, header.showsTitle ? SessionsSpacing.xs : 0)
                .accessibilityHidden(true)
            if header.showsTitle {
                Text(header.title)
                    .font(SessionsTypography.sectionTitle)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
            }
            if let subtitle = header.subtitle {
                Text(subtitle)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity)
        // Clear of the × on either side, so a centred title never runs under it.
        .padding(.horizontal, header.showsTitle ? closeRowInset : SessionsSpacing.lg)
        .padding(.top, SessionsSpacing.sm)
        .padding(.bottom, header.showsTitle ? SessionsSpacing.md : SessionsSpacing.xs)
        .overlay(alignment: .bottom) {
            if header.showsTitle {
                Rectangle()
                    .fill(brand.surfacePrimaryBorder.opacity(0.6))
                    .frame(height: 0.5)
            }
        }
        .contentShape(Rectangle())
        // A visible way out besides the pull: the sheet's × top leading, on a
        // card with a pinned title row. A grabber-only header floats over a
        // body that opens on its own full-bleed heading, where a × would sit
        // on that heading; there the grabber is the visible way out.
        .overlay(alignment: .topLeading) {
            if header.showsTitle {
                SessionsCloseButton { dismiss(offscreen: offscreen) }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .padding(.leading, SessionsSpacing.md)
                    .padding(.top, SessionsSpacing.md)
            }
        }
        .gesture(VerticalDismissPan(
            onChanged: { dragOffset = max(0, $0) },
            onEnded: { translation, velocity in
                guard dragOffset > 0 else { return }
                if translation > 140 || velocity > 800 {
                    dismiss(offscreen: offscreen)
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        dragOffset = 0
                    }
                }
            }
        ))
    }

    private var topRoundedShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: brand.radii.sheet,
            topTrailingRadius: brand.radii.sheet,
            style: .continuous
        )
    }

    // MARK: Animation state

    private var backdropOpacity: Double {
        guard appeared else { return 0 }
        return 0.62 * (1 - min(1, dragOffset / 320))
    }

    // MARK: Dismissal

    private func dismiss(offscreen: CGFloat) {
        withAnimation(.easeIn(duration: 0.26)) {
            appeared = false
            dragOffset = 0
        }
        Task {
            try? await Task.sleep(for: .seconds(0.26))
            onDismiss()
        }
    }
}

/// Drag-to-dismiss for a card header. The header sits inside the horizontal
/// paging scroll view, so a SwiftUI `DragGesture` there would compete with the
/// paging. This UIKit pan fails as soon as a drag reads as horizontal, leaving it
/// to the paging scroll view, and only tracks drags that start vertical.
struct VerticalDismissPan: UIGestureRecognizerRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> VerticalPanGestureRecognizer {
        VerticalPanGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: VerticalPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view).y
        switch recognizer.state {
        case .began, .changed:
            onChanged(translation)
        case .ended, .cancelled, .failed:
            onEnded(max(0, translation), recognizer.velocity(in: recognizer.view).y)
        default:
            break
        }
    }

    final class VerticalPanGestureRecognizer: UIPanGestureRecognizer {
        private var start: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if start == nil { start = touches.first?.location(in: view) }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible, let start, let point = touches.first?.location(in: view) {
                if abs(point.x - start.x) > abs(point.y - start.y) {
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
    }
}

/// Bridges into a SwiftUI `ScrollView`'s underlying `UIScrollView` to provide a
/// UIKit-quality follow-the-finger pull-to-dismiss for a ``SheetCarousel`` card
/// body. It disables bounce (so the body stays pinned at its top) and observes the
/// scroll's own pan recogniser: when the body is at the top and the user drags
/// down, the raw translation is reported via `onPull` so the parent carousel can
/// follow 1:1, and `onEnded` gives the final translation + downward velocity on
/// release. Reusing the scroll's own pan keeps the horizontal paging scroll view
/// untouched.
///
/// Place it as a zero-size child *inside* the card body's scroll content (e.g. in
/// a `ZStack`/`.background` of the body) so it can walk up to the enclosing
/// `UIScrollView`.
public struct ScrollPullToDismiss: UIViewRepresentable {
    var onPull: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void

    public init(onPull: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void) {
        self.onPull = onPull
        self.onEnded = onEnded
    }

    public func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    public func updateUIView(_ uiView: ProbeView, context: Context) {
        context.coordinator.onPull = onPull
        context.coordinator.onEnded = onEnded
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPull: onPull, onEnded: onEnded)
    }

    @MainActor
    public final class Coordinator: NSObject {
        var onPull: (CGFloat) -> Void
        var onEnded: (CGFloat, CGFloat) -> Void
        private weak var scrollView: UIScrollView?
        private var following = false

        init(onPull: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void) {
            self.onPull = onPull
            self.onEnded = onEnded
            super.init()
        }

        func attach(to scroll: UIScrollView) {
            guard scrollView !== scroll else { return }
            scrollView = scroll
            // Force the pan to engage even when the content fits the screen (a
            // non-bouncing scroll view's pan won't recognise otherwise).
            scroll.alwaysBounceVertical = true
            scroll.panGestureRecognizer.addTarget(self, action: #selector(handlePan))
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let scroll = scrollView else { return }
            let translation = pan.translation(in: scroll).y
            switch pan.state {
            case .began, .changed:
                if !following, scroll.contentOffset.y <= 0, translation > 0 {
                    following = true
                }
                if following {
                    onPull(max(0, translation))
                    // Pin the body at its top so it doesn't rubber-band — the sheet
                    // itself follows the finger instead (1:1, no double move).
                    scroll.contentOffset.y = 0
                }
            case .ended, .cancelled, .failed:
                if following {
                    following = false
                    scroll.contentOffset.y = 0
                    onEnded(max(0, translation), pan.velocity(in: scroll).y)
                }
            default:
                break
            }
        }
    }

    /// A do-nothing view that, once in the window, walks up to the enclosing
    /// `UIScrollView` and hands it to the coordinator. Retries on hierarchy changes
    /// + after a runloop turn in case the scroll view isn't wired up yet.
    public final class ProbeView: UIView {
        weak var coordinator: Coordinator?
        private var attached = false

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            attachSoon()
        }

        public override func didMoveToSuperview() {
            super.didMoveToSuperview()
            attachSoon()
        }

        private func attachSoon() {
            guard !attached, window != nil else { return }
            tryAttach()
            DispatchQueue.main.async { [weak self] in self?.tryAttach() }
        }

        private func tryAttach() {
            guard !attached, let coordinator, let scroll = enclosingScrollView() else { return }
            attached = true
            coordinator.attach(to: scroll)
        }
    }
}

private extension UIView {
    func enclosingScrollView() -> UIScrollView? {
        var candidate = superview
        while let current = candidate {
            if let scroll = current as? UIScrollView { return scroll }
            candidate = current.superview
        }
        return nil
    }
}
#endif
