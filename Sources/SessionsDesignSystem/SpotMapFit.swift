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

    // MARK: Seat map text — one rule on every client
    //
    // These constants have twins that must move with them: Android's
    // `SpotMapFit.kt` (packages/android-core) and the web's `SpotMapModel.ts`
    // / `SpotMapView.tsx`. Change one, change all three.

    /// A seat's number, as a share of the room its drawing gives it (the
    /// drawn width, or the cell's short side × `SpotIconDrawing.fill` for a
    /// narrow drawing): 0.42, so a fitted reformer's number fills its
    /// number window without touching its edges.
    public static let seatNumberShare = 0.42
    /// The largest a seat's number is set, in points.
    public static let seatNumberMaxSize = 13.0
    /// Under this many points the number isn't drawn: squeezed, it reads as
    /// noise (the map's accessibility children still name every seat).
    public static let seatNumberMinSize = 8.0

    /// A seat's number size in points for `labelRoom` points of drawing, or
    /// `nil` when it would be too small to read.
    public static func seatNumberSize(labelRoom: Double) -> Double? {
        let size = labelRoom * seatNumberShare
        return size >= seatNumberMinSize ? min(seatNumberMaxSize, size) : nil
    }

    /// A row letter's size as a share of a seat's drawn radius on screen,
    /// clamped to `rowLetterMinSize`…`rowLetterMaxSize` points, medium
    /// weight, in the map's ink at `rowLetterInkOpacity`.
    public static let rowLetterSeatShare = 0.95
    public static let rowLetterMinSize = 9.0
    public static let rowLetterMaxSize = 15.0
    public static let rowLetterInkOpacity = 0.42

    /// A row letter's size in points, for a seat drawn `seatRadius` points
    /// round: in step with the spots, never shouting over them nor too small
    /// to read.
    public static func rowLetterSize(seatRadius: Double) -> Double {
        min(rowLetterMaxSize, max(rowLetterMinSize, seatRadius * rowLetterSeatShare))
    }

    /// The gap between a spot's drawn edge and its row letter, as a share of
    /// the letter's size: close enough to read as the row's name, with room
    /// enough to breathe beside the spot — 9pt at a fitted studio's 15pt
    /// letters.
    public static let rowLetterGapShare = 0.6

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
    /// sit in the middle of the card, the same distance from both its edges,
    /// even when a stage set off to one side reaches past them.
    public static func centred(minX: Double, maxX: Double, on center: Double) -> (minX: Double, maxX: Double) {
        let half = max(center - minX, maxX - center)
        return (center - half, center + half)
    }
}
