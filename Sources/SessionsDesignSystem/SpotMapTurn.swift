import CoreGraphics

/// Turning a map to fit its box — the web's `spot-map/orientation.ts`.
///
/// Maps are authored the way the room is drawn, the front at the top, and
/// most rooms are wider than deep. A studio of two long lines of reformers
/// down one wall (eight and three, under the street windows) is tall
/// and thin: drawn upright across a phone it is either tiny or taller than the
/// screen. Turned a quarter, the same room fills the width.
///
/// The turn is a quarter *counter-clockwise* of the layout: the authored top
/// (the front, the street) ends up on the left. It turns the coordinates, not
/// the picture — numbers, faces and labels are still drawn upright, since
/// every native map draws its numbers upright whatever a spot's rotation.
public enum SpotMapTurn {
    /// How much larger a turned map must draw before it is worth turning: a
    /// room only a little larger on its side is better left the way the venue
    /// draws it, where the buyer recognises it.
    public static let advantage = 1.15

    /// The turn, in degrees: a quarter counter-clockwise.
    public static let degrees = -90.0

    /// Whether a map whose authored extent is `content` should draw turned in
    /// `box`: only when turned it draws more than ``advantage`` times larger.
    public static func decide(content: CGSize, box: CGSize) -> Bool {
        guard content.width > 0, content.height > 0, box.width > 0, box.height > 0 else { return false }
        let upright = min(box.width / content.width, box.height / content.height)
        let turned = min(box.width / content.height, box.height / content.width)
        return turned > upright * advantage
    }

    /// A map point where the turned layout draws it: what SVG's `rotate(-90)`
    /// does. The authored top lands on the left, the authored left at the bottom.
    public static func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: y, y: -x)
    }

    /// A map rectangle as the turned layout draws it.
    public static func rect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minY, y: -rect.maxX, width: rect.height, height: rect.width)
    }
}

extension SpotMapSpot {
    /// The spot on the turned layout: moved, and its drawing turned with the
    /// room. Its number stays upright.
    public func quarterTurned() -> SpotMapSpot {
        let at = SpotMapTurn.point(x, y)
        var turned = SpotMapSpot(
            id: id, label: label, number: number, x: at.x, y: at.y, rotation: rotation + SpotMapTurn.degrees,
            icon: icon, cellWidth: cellWidth, cellDepth: cellDepth, wheelchair: wheelchair,
            accessible: accessible, companion: companion, state: state
        )
        turned.rowLabel = rowLabel
        turned.sectionId = sectionId
        turned.rowIndex = rowIndex
        return turned
    }
}

extension SpotMapStageShape {
    /// The stage on the turned layout.
    public func quarterTurned() -> SpotMapStageShape {
        let at = SpotMapTurn.point(x, y)
        return SpotMapStageShape(
            x: at.x, y: at.y, width: width, depth: depth, label: label,
            rotation: rotation + SpotMapTurn.degrees, icon: icon, labelDisplay: labelDisplay
        )
    }
}

extension SpotMapMarking {
    /// The street, wall or door on the turned layout; a street along the
    /// front runs down the left side.
    public func quarterTurned() -> SpotMapMarking {
        let at = SpotMapTurn.point(x, y)
        return SpotMapMarking(
            kind: kind, label: label, x: at.x, y: at.y, width: width, height: height,
            rotation: rotation + SpotMapTurn.degrees
        )
    }
}
