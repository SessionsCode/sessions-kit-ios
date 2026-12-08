import CoreGraphics
import Foundation

/// What a still picture of a seat map frames, in map units: the spots' cells,
/// and the stage as a landmark. The same rule as the web's `framedStage` and
/// Android's.
///
/// A stage rarely lines up with the seats: it sits off to one side or runs
/// wider than the rows. Fitting the frame to both would push the spots
/// off-centre. So a square-on stage in front of or behind the spots that faces
/// at least a third of them is drawn as their front: the width it faces them
/// with, centred on them, adding only its depth. One that faces only a corner
/// keeps its place, trimmed to their span. Beside the spots, the same along
/// their depth. A stage at an angle is drawn whole and at its angle; one that
/// faces none of the spots is drawn whole.
public enum SpotMapFraming {
    /// Room around what is framed, in map units, so edges don't touch: half a
    /// spot's cell, never more than this (``padding(for:)``). A fixed 4 is one
    /// theatre seat, but a margin wider than the room on a studio map of
    /// 1 × 2.4 reformers.
    static let padding = 4.0

    /// ``padding`` for these cells: half the largest, at most 4. The same as
    /// the web's `framePadding` and Android's.
    static func padding(for cells: [Cell]) -> Double {
        let largest = cells.map { max($0.width, $0.depth) }.max() ?? 0
        return largest > 0 ? min(padding, largest / 2) : padding
    }
    /// How much of the spots' span a stage must face to be drawn as their front.
    static let frontShare = 1.0 / 3

    /// A spot's cell.
    public struct Cell: Sendable, Hashable {
        public let x, y, width, depth: Double

        public init(x: Double, y: Double, width: Double, depth: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.depth = depth
        }
    }

    /// The room's stage, as the map stores it.
    public struct Stage: Sendable, Hashable {
        public let x, y, width, depth, rotation: Double
        public let label: String

        public init(x: Double, y: Double, width: Double, depth: Double, rotation: Double, label: String) {
            self.x = x
            self.y = y
            self.width = width
            self.depth = depth
            self.rotation = rotation
            self.label = label
        }
    }

    /// The window cut to `aspect` (height over width) so a picture fills its
    /// box: a taller window keeps its width and is cropped to a band centred
    /// on `focus` (kept inside it), so their spot is in view and large; a
    /// wider one gains height around its middle. The band never shows less
    /// than `minShare` of the room's depth — past that it widens instead. By
    /// default that is all of it: a room with reformers cut out of it reads as
    /// a bug, so the whole room is drawn, centred. The web's `cropAround` and
    /// Android's.
    public static func crop(_ window: CGRect, aspect: Double, focus: CGPoint, minShare: Double = 1) -> CGRect {
        guard aspect > 0, window.width > 0 else { return window }
        var height = window.width * aspect
        if height >= window.height {
            return CGRect(x: window.minX, y: window.minY + (window.height - height) / 2, width: window.width, height: height)
        }
        var x = window.minX, width = window.width
        if height < window.height * minShare {
            height = window.height * minShare
            width = height / aspect
            x = window.minX + (window.width - width) / 2
        }
        let y = min(max(focus.y - height / 2, window.minY), window.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A corner of the picture.
    public enum Corner: Sendable, Hashable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
    }

    /// Where a "Your spot" badge over the picture hides the least: the corner
    /// covering the fewest spots (a badge takes about 40% of the width and
    /// 30% of the height), and of those the one farthest from their own. The
    /// web's `badgeCorner` and Android's.
    public static func badgeCorner(window: CGRect, spots: [CGPoint], focus: CGPoint) -> Corner {
        let fx = (focus.x - window.minX) / window.width
        let fy = (focus.y - window.minY) / window.height
        let options: [(Corner, trailing: Bool, bottom: Bool)] = [
            (.topLeading, false, false), (.topTrailing, true, false),
            (.bottomLeading, false, true), (.bottomTrailing, true, true),
        ]
        var best = Corner.topLeading
        var bestScore = Double.infinity
        for option in options {
            let covered = spots.filter { spot in
                let sx = (spot.x - window.minX) / window.width
                let sy = (spot.y - window.minY) / window.height
                let inX = option.trailing ? sx >= 0.6 : sx <= 0.4
                let inY = option.bottom ? sy >= 0.7 : sy <= 0.3
                return inX && inY
            }.count
            let distance = hypot((option.trailing ? 1 : 0) - fx, (option.bottom ? 1 : 0) - fy)
            let score = Double(covered) * 10 - distance
            if score < bestScore {
                bestScore = score
                best = option.0
            }
        }
        return best
    }

    /// The window to draw and the stage in it; nil when there are no spots.
    public static func frame(cells: [Cell], stage: Stage?) -> (window: CGRect, stage: SpotMapStageShape?)? {
        guard !cells.isEmpty else { return nil }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for cell in cells {
            minX = min(minX, cell.x - cell.width / 2)
            maxX = max(maxX, cell.x + cell.width / 2)
            minY = min(minY, cell.y - cell.depth / 2)
            maxY = max(maxY, cell.y + cell.depth / 2)
        }
        let inset = Self.padding(for: cells)
        let drawn = stage.map { framedStage($0, minX: minX, maxX: maxX, minY: minY, maxY: maxY, padding: inset) }
        if let drawn {
            minX = min(minX, drawn.x - drawn.extentX / 2)
            maxX = max(maxX, drawn.x + drawn.extentX / 2)
            minY = min(minY, drawn.y - drawn.extentY / 2)
            maxY = max(maxY, drawn.y + drawn.extentY / 2)
        }
        let window = CGRect(
            x: minX - inset, y: minY - inset,
            width: maxX - minX + inset * 2, height: maxY - minY + inset * 2
        )
        return (window, drawn)
    }

    /// The stage as drawn. A square-on stage comes back square to the page,
    /// its `width` and `depth` along the page's axes; only an angled one keeps
    /// a rotation, with its size along its own axes.
    private static func framedStage(
        _ stage: Stage, minX: Double, maxX: Double, minY: Double, maxY: Double, padding: Double
    ) -> SpotMapStageShape {
        let radians = stage.rotation * .pi / 180
        let cosine = abs(cos(radians)), sine = abs(sin(radians))
        let extentX = stage.width * cosine + stage.depth * sine
        let extentY = stage.width * sine + stage.depth * cosine
        let whole = SpotMapStageShape(x: stage.x, y: stage.y, width: extentX, depth: extentY, label: stage.label)

        let quarter = (stage.rotation.truncatingRemainder(dividingBy: 90) + 90).truncatingRemainder(dividingBy: 90) / 90
        guard min(quarter, 1 - quarter) <= 0.005 else {
            return SpotMapStageShape(
                x: stage.x, y: stage.y, width: stage.width, depth: stage.depth, label: stage.label, rotation: stage.rotation
            )
        }

        let boxMinX = stage.x - extentX / 2, boxMaxX = stage.x + extentX / 2
        let boxMinY = stage.y - extentY / 2, boxMaxY = stage.y + extentY / 2
        let gapY = max(boxMinY - maxY, minY - boxMaxY)
        let gapX = max(boxMinX - maxX, minX - boxMaxX)

        // In front or behind: keep its depth, across the spots.
        if gapY >= gapX {
            guard let across = faced(from: boxMinX, to: boxMaxX, spotsFrom: minX, to: maxX, padding: padding) else { return whole }
            return SpotMapStageShape(x: across.middle, y: stage.y, width: across.length, depth: extentY, label: stage.label)
        }
        // Beside them: the same along their depth.
        guard let along = faced(from: boxMinY, to: boxMaxY, spotsFrom: minY, to: maxY, padding: padding) else { return whole }
        return SpotMapStageShape(x: stage.x, y: along.middle, width: extentX, depth: along.length, label: stage.label)
    }

    /// The part of a stage's run that faces the spots: trimmed to their span
    /// (with the padding), and centred on them if it faces enough of them. Nil
    /// when it faces none.
    private static func faced(
        from low: Double, to high: Double, spotsFrom spotsLow: Double, to spotsHigh: Double, padding: Double
    ) -> (middle: Double, length: Double)? {
        let trimmedLow = max(low, spotsLow - padding)
        let trimmedHigh = min(high, spotsHigh + padding)
        guard trimmedHigh > trimmedLow else { return nil }
        let length = trimmedHigh - trimmedLow
        let span = spotsHigh - spotsLow + padding * 2
        let middle = length / span >= frontShare ? (spotsLow + spotsHigh) / 2 : (trimmedLow + trimmedHigh) / 2
        return (middle, length)
    }
}
