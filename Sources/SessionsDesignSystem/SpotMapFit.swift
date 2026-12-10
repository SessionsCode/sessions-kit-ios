import CoreGraphics
import Foundation

/// How a seat picker fits a room to its card: to what the spots actually
/// draw, with the row letters close beside their rows and the rows centred.
///
/// A block's cell is the floor a spot is given, not what it draws: a
/// reformer is a third as wide as its cell, so fitting the cells left a
/// band of empty floor between every reformer and past both ends of a row,
/// and the room drew small inside a wide card. Android's `SpotMapFit` is the
/// same math.
public enum SpotMapFit {
    /// Half the box `spot`'s drawing covers on the map, turned with its row:
    /// its block's drawing at the size `SpotMapDrawing.draw` paints it, or a
    /// disc (a wheelchair space's square) the cell's short side across.
    public static func drawnHalfExtent(
        icon: String?,
        wheelchair: Bool,
        cellWidth: Double,
        cellDepth: Double,
        rotation: Double
    ) -> (x: Double, y: Double) {
        let width: Double
        let depth: Double
        if let drawing = icon.flatMap({ SpotIconDrawing.all[$0] }), !wheelchair {
            let scale = drawing.scale(cellWidth: cellWidth, cellDepth: cellDepth)
            width = drawing.width * scale
            depth = drawing.depth * scale
        } else {
            width = min(cellWidth, cellDepth) * SpotIconDrawing.fill
            depth = width
        }
        let radians = rotation * .pi / 180
        let cosine = abs(cos(radians)), sine = abs(sin(radians))
        return ((width * cosine + depth * sine) / 2, (width * sine + depth * cosine) / 2)
    }

    /// The gap between a spot's drawn edge and its row letter, as a share of
    /// the letter's size: close enough to read as the row's name.
    public static let rowLetterGapShare = 0.3

    /// Half a capital's width, as a share of its size.
    public static let letterHalfWidthShare = 0.36

    /// How far a row letter's centre sits from its end spot's centre, along
    /// the row: just past the spot's drawn edge, not a spot pitch away.
    public static func rowLetterOffset(drawnHalfAlong: Double, letterSize: Double) -> Double {
        drawnHalfAlong + letterSize * (rowLetterGapShare + letterHalfWidthShare)
    }

    /// The room a row letter takes past its end spot's drawn edge.
    public static func rowLetterRoom(letterSize: Double) -> Double {
        letterSize * (rowLetterGapShare + letterHalfWidthShare * 2)
    }

    /// `bounds` widened just enough that `center` is its middle: the rows
    /// sit in the middle of the card, with the letters at both ends the
    /// same distance from its edges, even when a stage set off to one side
    /// reaches past them.
    public static func centred(minX: Double, maxX: Double, on center: Double) -> (minX: Double, maxX: Double) {
        let half = max(center - minX, maxX - center)
        return (center - half, center + half)
    }
}
