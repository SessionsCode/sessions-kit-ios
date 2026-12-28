import SwiftUI

/// The scroller a spot map draws in, with zoom: two fingers draw the map up
/// to ``maximum`` times larger around the point between them, and − and +
/// in its corner step it in and out around the middle — the web map's own
/// zoom cluster (`SpotMapView`), and the way in for a thumb that can't pinch
/// or a VoiceOver user. Zoomed, the map scrolls both ways inside the box it
/// had at its fitted size, so the sheet around it never grows.
///
/// The map draws itself at `zoom`, so its seats stay sharp and its taps land
/// on the seat drawn there; this only owns the zoom and the scroll.
public struct SpotMapZoomScroll<Content: View>: View {
    /// The map's height at its fitted size: the box it keeps when zoomed in.
    let fittedHeight: CGFloat
    @Binding var zoom: CGFloat
    let content: () -> Content

    /// How far in the map can be drawn.
    public static var maximum: CGFloat { 4 }
    /// How far one − or + steps.
    static var step: CGFloat { 1.5 }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.brandTheme) private var brand
    @State private var position = ScrollPosition()
    @State private var offset: CGPoint = .zero
    @State private var viewport: CGSize = .zero
    @State private var contentSize: CGSize = .zero
    /// The edges with more of the map past them, kept apart from `offset`
    /// so `body` never reads the scroll: a pan redraws the fade only when an
    /// edge turns on or off, not the whole map on every frame.
    @State private var more = MoreEdges()
    /// Where a zoom asked the map to scroll, and how large it asked the map
    /// to grow. The scroll is applied as the map lays out at its new size and
    /// kept until it has: scrolled sooner, the scroller cuts it to the
    /// smaller map it still has — and the fingers often lift before the last
    /// size lands — so a pinch toward an edge slid the map from under them.
    @State private var pendingScroll: (target: CGPoint, size: CGSize)?
    /// The zoom and scroll a pinch started from, and where in the box the
    /// fingers were, so it scales from there rather than compounding every
    /// frame.
    @State private var pinchStart: (zoom: CGFloat, x: SpotMapPinch.Axis, y: SpotMapPinch.Axis, focus: CGPoint)?

    /// The padding of the card the map sits in: see ``init(fittedHeight:zoom:bleed:content:)``.
    let bleed: CGFloat
    /// The card's padding above the map, which it bleeds over the same way.
    let bleedTop: CGFloat

    /// `bleed` is the padding either side of the map in the card it sits in
    /// (`bleedTop` the padding above it): the scroller reaches out over it so
    /// a zoomed map runs to the card's edges, and keeps it as room at that
    /// end of the scroll, so the map rests where it did and never stops flush
    /// against an edge. Wherever more of the map lies past an edge, that edge
    /// fades.
    ///
    /// `legend`, when given, shares one bar under the map with the − and +
    /// buttons — the key at the leading edge, the zoom at the trailing — so
    /// nothing floats over the map and no seat sits under the buttons.
    public init(fittedHeight: CGFloat, zoom: Binding<CGFloat>, bleed: CGFloat = 0, bleedTop: CGFloat = 0, legend: AnyView? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.legend = legend
        self.fittedHeight = fittedHeight
        self._zoom = zoom
        self.bleed = bleed
        self.bleedTop = bleedTop
        self.content = content
    }

    /// The key that shares the bar under the map with the zoom buttons.
    let legend: AnyView?

    /// The room kept under the map at the end of its scroll: the strip the
    /// floating buttons sit in, or none when they sit in the bar below.
    private var bottomRoom: CGFloat { legend == nil ? Self.controlsRoom : 0 }

    public var body: some View {
        if let legend {
            VStack(spacing: SessionsSpacing.sm) {
                scroller
                if typeSize.isAccessibilitySize {
                    // The key gets the width; the zoom goes under it.
                    VStack(alignment: .trailing, spacing: SessionsSpacing.sm) {
                        legend.frame(maxWidth: .infinity, alignment: .leading)
                        controls
                    }
                } else {
                    HStack(alignment: .center, spacing: SessionsSpacing.md) {
                        legend.frame(maxWidth: .infinity, alignment: .leading)
                        controls
                    }
                }
            }
        } else {
            scroller.overlay(alignment: .bottomTrailing) {
                controls.padding(SessionsSpacing.sm)
            }
        }
    }

    private var scroller: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: false) {
            content()
                .padding(.horizontal, bleed)
                .padding(.top, bleedTop)
                // A strip under the map for the − and + buttons, so they
                // never sit over a row's letter or its last seat.
                .padding(.bottom, bottomRoom)
        }
        // Fitted, the map fills this box exactly and only scrolls sideways
        // when its seats would be too small to tap, as it always has.
        .frame(height: fittedHeight + bottomRoom + bleedTop)
        .scrollBounceBehavior(.basedOnSize)
        // Two fingers are the pinch's alone, as on Android: left on, the
        // scroller's own two-finger pan could put back the scroll it started
        // from over the one the pinch asked for, and the map grew from its
        // corner, sliding out from under the fingers.
        .scrollDisabled(pinchStart != nil)
        .gesture(SpotMapPinchRecognizer(changed: pinched))
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGPoint.self, of: { $0.contentOffset }) { _, new in offset = new }
        .onScrollGeometryChange(for: CGSize.self, of: { $0.containerSize }) { _, new in viewport = new }
        .onScrollGeometryChange(for: MoreEdges.self, of: { moreEdges($0) }) { _, new in more = new }
        .onScrollGeometryChange(for: CGSize.self, of: { $0.contentSize }) { _, size in
            contentSize = size
            applyPendingScroll()
        }
        .mask { edgeFade }
        // Out over the card's padding.
        .padding(.horizontal, -bleed)
        .padding(.top, -bleedTop)
    }

    /// Scrolls to where the last zoom asked, as far as the map laid out so
    /// far allows, and stops asking once the map has reached the size the
    /// zoom asked for.
    private func applyPendingScroll() {
        guard let pending = pendingScroll else { return }
        let room = CGSize(width: max(0, contentSize.width - viewport.width), height: max(0, contentSize.height - viewport.height))
        position.scrollTo(point: CGPoint(x: min(pending.target.x, room.width), y: min(pending.target.y, room.height)))
        if abs(contentSize.width - pending.size.width) < 1, abs(contentSize.height - pending.size.height) < 1 {
            pendingScroll = nil
        }
    }

    // MARK: Edges

    /// How far into the map the fade at an edge with more past it reaches.
    static var edgeFade: CGFloat { 20 }

    /// Which edges of the box have more of the map past them.
    struct MoreEdges: Equatable {
        var leading = false
        var trailing = false
        var top = false
        var bottom = false
    }

    /// The edges with more of the map past them, scrolled as `geometry` is.
    /// The padding at the map's sides and top and the strip under it are
    /// not more map: scrolled into them, the map's own edge is in view and
    /// its last column or row draws whole.
    private func moreEdges(_ geometry: ScrollGeometry) -> MoreEdges {
        let offset = geometry.contentOffset
        let room = CGSize(
            width: geometry.contentSize.width - geometry.containerSize.width,
            height: geometry.contentSize.height - geometry.containerSize.height
        )
        return MoreEdges(
            leading: offset.x > bleed + 0.5,
            trailing: offset.x < room.width - bleed - 0.5,
            top: offset.y > bleedTop + 0.5,
            bottom: offset.y < room.height - bottomRoom - 0.5
        )
    }

    /// Opaque where the map shows, fading out toward each edge that has
    /// more of the map past it.
    private var edgeFade: some View {
        func stops(_ length: CGFloat, before: Bool, after: Bool) -> [Gradient.Stop] {
            let share = length > 0 ? min(Self.edgeFade / length, 0.25) : 0
            return [
                .init(color: before ? .clear : .black, location: 0),
                .init(color: .black, location: share),
                .init(color: .black, location: 1 - share),
                .init(color: after ? .clear : .black, location: 1),
            ]
        }
        return Rectangle()
            .fill(LinearGradient(
                stops: stops(viewport.width, before: more.leading, after: more.trailing),
                startPoint: .leading, endPoint: .trailing
            ))
            .mask(LinearGradient(
                stops: stops(viewport.height, before: more.top, after: more.bottom),
                startPoint: .top, endPoint: .bottom
            ))
    }

    // MARK: Pinch

    /// Two fingers, as they move: `scale` since they touched down, and
    /// where between them they are now, in the box. The map point that was
    /// under them stays under them, as they spread and as they drift — the
    /// same as Android's. SwiftUI's `MagnifyGesture`, used before, only
    /// ever knew where the pinch began.
    private func pinched(scale: CGFloat, location: CGPoint, ended: Bool) {
        if ended {
            pinchStart = nil
            return
        }
        let start = pinchStart ?? (zoom, axes.x, axes.y, location)
        if pinchStart == nil { pinchStart = start }
        zoom(
            to: start.zoom * scale, from: start.zoom,
            keeping: start.focus, under: location, axes: (start.x, start.y)
        )
    }

    /// The scroller as it is now. The map never draws smaller than the box.
    private var axes: (x: SpotMapPinch.Axis, y: SpotMapPinch.Axis) {
        (
            SpotMapPinch.Axis(scroll: offset.x, length: max(contentSize.width, viewport.width)),
            SpotMapPinch.Axis(scroll: offset.y, length: max(contentSize.height, viewport.height))
        )
    }

    /// Draws the map at `next` (from `from`, where the scroller was at
    /// `axes`), keeping the map point that was under `focusFrom` in the box
    /// under `focusTo`.
    private func zoom(to next: CGFloat, from: CGFloat, keeping focusFrom: CGPoint, under focusTo: CGPoint, axes: (x: SpotMapPinch.Axis, y: SpotMapPinch.Axis)) {
        let next = min(max(next, 1), Self.maximum)
        let ratio = next / from
        let x = SpotMapPinch.zoom(axes.x, from: focusFrom.x, to: focusTo.x, ratio: ratio, lead: bleed, trail: bleed, viewport: viewport.width)
        let y = SpotMapPinch.zoom(axes.y, from: focusFrom.y, to: focusTo.y, ratio: ratio, lead: bleedTop, trail: bottomRoom, viewport: viewport.height)
        zoom = next
        pendingScroll = (CGPoint(x: x.scroll, y: y.scroll), CGSize(width: x.length, height: y.length))
        // Held at 1× or 4×, the map keeps its size and no layout comes to
        // apply the scroll: two fingers drifting there still move it.
        applyPendingScroll()
    }

    /// − or +: a step around the middle of the box.
    private func step(_ factor: CGFloat) {
        let middle = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let next = min(max(zoom * factor, 1), Self.maximum)
        guard next != zoom else { return }
        zoom(to: next, from: zoom, keeping: middle, under: middle, axes: axes)
    }

    // MARK: Controls

    /// The strip under the map the − and + buttons sit in.
    static var controlsRoom: CGFloat { 36 + SessionsSpacing.sm * 2 }

    private var controls: some View {
        // Side by side, the strip's own height, as a map app's zoom.
        HStack(spacing: 0) {
            control("minus", label: L10n.string("spotMap.zoomOut"), enabled: zoom > 1) { step(1 / Self.step) }
            Divider().frame(height: 20)
            control("plus", label: L10n.string("spotMap.zoomIn"), enabled: zoom < Self.maximum) { step(Self.step) }
        }
        .background(.regularMaterial, in: brand.radii.roundShape)
    }

    private func control(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: 44, height: 36)
                // The capsule stays the strip's height; the finger gets a
                // full 44 by 44, reaching into the strip's padding.
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .padding(.vertical, -4)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

/// A pinch that says where between the fingers it is as they move, which
/// SwiftUI's `MagnifyGesture` never does: only where the pinch began. It
/// recognizes alongside the scroller's own pan, which the scroller turns off
/// while two fingers are down.
private struct SpotMapPinchRecognizer: UIGestureRecognizerRepresentable {
    let changed: (_ scale: CGFloat, _ location: CGPoint, _ ended: Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            // Lifting one finger leaves a pinch of one: hold until the
            // other comes back, or both lift.
            guard recognizer.numberOfTouches >= 2 else { return }
            changed(recognizer.scale, context.converter.localLocation, false)
        default:
            changed(1, .zero, true)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Alongside the map's own scroller, which turns its pan off while
        /// two fingers are down: kept from it, the pinch never began once
        /// the scroller's pan had.
        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
    }
}
