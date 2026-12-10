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

    @Environment(\.brandTheme) private var brand
    @State private var position = ScrollPosition()
    @State private var offset: CGPoint = .zero
    @State private var viewport: CGSize = .zero
    /// Where a zoom asked the map to scroll, applied once the map has laid
    /// out at its new size: scrolled sooner, the scroller clamps the offset
    /// to the smaller map it still has.
    @State private var pendingScroll: CGPoint?
    /// The zoom and scroll a pinch started from, so it scales from there
    /// rather than compounding every frame.
    @State private var pinchStart: (zoom: CGFloat, offset: CGPoint)?

    public init(fittedHeight: CGFloat, zoom: Binding<CGFloat>, @ViewBuilder content: @escaping () -> Content) {
        self.fittedHeight = fittedHeight
        self._zoom = zoom
        self.content = content
    }

    public var body: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: false) {
            content()
                .simultaneousGesture(pinch)
                // A strip under the map for the − and + buttons, so they
                // never sit over a row's letter or its last seat.
                .padding(.bottom, Self.controlsRoom)
        }
        // Fitted, the map fills this box exactly and only scrolls sideways
        // when its seats would be too small to tap, as it always has.
        .frame(height: fittedHeight + Self.controlsRoom)
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGPoint.self, of: { $0.contentOffset }) { _, new in offset = new }
        .onScrollGeometryChange(for: CGSize.self, of: { $0.containerSize }) { _, new in viewport = new }
        .onScrollGeometryChange(for: CGSize.self, of: { $0.contentSize }) { _, size in
            guard let pendingScroll else { return }
            self.pendingScroll = nil
            position.scrollTo(point: CGPoint(
                x: min(pendingScroll.x, max(0, size.width - viewport.width)),
                y: min(pendingScroll.y, max(0, size.height - viewport.height))
            ))
        }
        .overlay(alignment: .bottomTrailing) { controls }
    }

    // MARK: Pinch

    private var pinch: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let start = pinchStart ?? (zoom, offset)
                if pinchStart == nil { pinchStart = start }
                // Where the fingers started, on screen and on the map as it
                // was then drawn.
                let anchor = value.startLocation
                let onScreen = CGPoint(x: anchor.x - start.offset.x, y: anchor.y - start.offset.y)
                zoom(to: start.zoom * value.magnification, from: start.zoom, around: anchor, onScreen: onScreen)
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// Draws the map at `next` (from `from`), keeping the map point
    /// `anchor` (in the map as drawn at `from`) at `onScreen` in the box.
    private func zoom(to next: CGFloat, from: CGFloat, around anchor: CGPoint, onScreen: CGPoint) {
        let next = min(max(next, 1), Self.maximum)
        guard next != zoom else { return }
        let ratio = next / from
        let target = CGPoint(
            x: max(0, anchor.x * ratio - onScreen.x),
            y: max(0, anchor.y * ratio - onScreen.y)
        )
        zoom = next
        pendingScroll = target
    }

    /// − or +: a step around the middle of the box.
    private func step(_ factor: CGFloat) {
        let middle = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        zoom(
            to: zoom * factor, from: zoom,
            around: CGPoint(x: offset.x + middle.x, y: offset.y + middle.y), onScreen: middle
        )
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
        .padding(SessionsSpacing.sm)
    }

    private func control(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(brand.surfacePrimaryText)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}
