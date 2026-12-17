import CoreGraphics

/// The scroll a pinch on a spot map asks for, one axis at a time — Android's
/// `SpotMapPinch` is the same maths.
///
/// The map is drawn `ratio` times larger and the scroller keeps the map point
/// that was under the fingers (`from`, in the box) under `to`. The answer is
/// cut to the room the *larger* map has to scroll, worked out here rather
/// than read from the scroller, which only learns the new size once the map
/// has laid out.
public enum SpotMapPinch {
    /// One axis of the scroller: how far it is scrolled, and how long its
    /// content is.
    public struct Axis: Equatable, Sendable {
        public var scroll: CGFloat
        public var length: CGFloat

        public init(scroll: CGFloat, length: CGFloat) {
            self.scroll = scroll
            self.length = length
        }
    }

    /// The axis once the map is drawn `ratio` times larger. `lead` and
    /// `trail` are the parts of the content before and after the map that
    /// don't grow with it (the padding the map scrolls to at its ends, the
    /// strip under it for the − and + buttons); `viewport` is the box's length.
    public static func zoom(_ axis: Axis, from: CGFloat, to: CGFloat, ratio: CGFloat, lead: CGFloat, trail: CGFloat, viewport: CGFloat) -> Axis {
        let length = (axis.length - lead - trail) * ratio + lead + trail
        let room = max(0, length - viewport)
        // The map point under the fingers, measured from the map's own start,
        // grows by the ratio.
        let point = (axis.scroll + from - lead) * ratio + lead
        return Axis(scroll: min(max(point - to, 0), room), length: length)
    }
}
