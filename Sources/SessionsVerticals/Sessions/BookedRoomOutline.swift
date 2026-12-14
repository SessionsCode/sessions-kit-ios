import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// The booked room's outline: what the booked card paints while the room
// itself is read. One small read — the map's block rules, the stage, the
// markings and the viewer's spots, no spot rows and no occupancy — expanded
// here into every spot's place, so the card draws the room at its real shape
// with the party's own spots lit where they sit, and the room fades in over it.

/// The map's shape for the booked card's placeholder: its blocks as rules
/// (`SpotMap.blocks`, the map's wire format) and the few spots an operator
/// moved by hand (`overrides`), so every spot can be placed without reading
/// a section's rows. Kept by the client, so a booked page opened again —
/// even after a relaunch — paints it before any read lands. The same
/// document as Android's.
struct BookedRoomOutlineQuery: CachedGraphQLOperation {
    static let operationName = "BookedRoomOutline"
    static let document = """
    query BookedRoomOutline($id: ID!) {
      session(id: $id) {
        id
        spotMap {
          map {
            id
            stage { kind label x y width depth rotation form icon labelDisplay }
            elements { kind label x y width height rotation }
            sections { id assignment }
            blocks {
              id
              section { id }
              kind
              icon
              accessible
              rows
              spotsPerRow
              spotsPerRowByRow
              origin { x y }
              spotSpacing
              rowSpacing
              curveRadius
              curveCenter { x y }
              stagger
              rotation
              aisles
              aisleWidth
              faceToward { x y }
              skipRows
              skipSpots
            }
            overrides { spotId x y rotation kind accessible }
          }
          viewerSpotIds
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let id: ID
    }

    typealias Stage = SessionBookingQuery.SessionData.SpotMap.Map.Stage
    typealias Element = SessionBookingQuery.SessionData.SpotMap.Map.Element

    struct Data: Decodable, Sendable {
        struct Session: Decodable, Sendable {
            struct SpotMap: Decodable, Sendable {
                struct Map: Decodable, Sendable {
                    struct Section: Decodable, Sendable {
                        let id: ID
                        let assignment: String
                    }
                    struct Ref: Decodable, Sendable { let id: ID }
                    struct Block: Decodable, Sendable {
                        let id: ID
                        let section: Ref
                        let kind: String
                        let icon: String?
                        let accessible: Bool
                        let rows: Int
                        let spotsPerRow: Int?
                        let spotsPerRowByRow: [Int]?
                        let origin: SpotBlockRule.Point
                        let spotSpacing: Double
                        let rowSpacing: Double
                        let curveRadius: Double?
                        let curveCenter: SpotBlockRule.Point?
                        let stagger: Double?
                        let rotation: Double?
                        let aisles: [Int]?
                        let aisleWidth: Double?
                        let faceToward: SpotBlockRule.Point?
                        let skipRows: [Int]?
                        let skipSpots: [String]?
                    }
                    struct Override: Decodable, Sendable {
                        let spotId: String
                        let x: Double?
                        let y: Double?
                        let rotation: Double?
                        let kind: String?
                        let accessible: Bool?
                    }
                    let id: ID
                    let stage: Stage?
                    let elements: [Element]?
                    let sections: [Section]
                    let blocks: [Block]
                    let overrides: [Override]
                }
                let map: Map
                let viewerSpotIds: [ID]
            }
            let id: ID
            let spotMap: SpotMap?
        }
        let session: Session?
    }

    let variables: Variables

    init(sessionId: ID) {
        variables = .init(id: sessionId)
    }
}

/// One block's rule, as far as where its spots sit: the geometry half of the
/// web's `SpotBlockRule` (`packages/core/spot-map.ts`), with no labels or
/// numbering — a placeholder names no spot.
struct SpotBlockRule: Sendable, Hashable {
    struct Point: Decodable, Sendable, Hashable {
        let x: Double
        let y: Double
    }

    /// A spot the rule places: its id (`<blockId>-<rowIndex>-<spotIndex>`, the
    /// server's own), where it sits and which way it faces.
    struct Placed: Sendable, Hashable {
        let id: String
        let x: Double
        let y: Double
        let rotation: Double
    }

    /// The block's bare id.
    let id: String
    let rows: Int
    /// Spots in every row; ignored when `spotsPerRowByRow` gives each row's own.
    let spotsPerRow: Int
    /// Each row's own count, front row first; a row past its end has none.
    var spotsPerRowByRow: [Int]? = nil
    let origin: Point
    let spotSpacing: Double
    let rowSpacing: Double
    var curveRadius: Double?
    var curveCenter: Point?
    var stagger: Double?
    var rotation: Double?
    var aisles: [Int]?
    var aisleWidth: Double?
    var faceToward: Point?
    var skipRows: [Int]?
    var skipSpots: [String]?

    /// Every spot the rule makes, in row order: the web's `expandSpotBlock`,
    /// positions and facings only, to the same three places the server
    /// stores them to — so a spot lands where the room will draw it.
    func placed() -> [Placed] {
        let skipRows = Set(self.skipRows ?? [])
        let skipSpots = Set(self.skipSpots ?? [])
        let aisles = Set(self.aisles ?? [])
        let aisleWidth = self.aisleWidth ?? 1
        let stagger = self.stagger ?? 0
        // An absolute centre sets the radius and the bearing: every block
        // sharing it is exactly concentric.
        let focusRadius = curveCenter.map { hypot(origin.x - $0.x, origin.y - $0.y) }
        let blockRotation = Self.blockRotation(origin: origin, curveCenter: curveCenter, rotation: rotation)
        let radius0: Double? = if let focusRadius, focusRadius > 0 { focusRadius } else { curveRadius }
        let curveFocus: Point? = {
            guard let radius0, radius0 > 0 else { return nil }
            if let curveCenter { return curveCenter }
            let offset = Self.rotate(0, -radius0, by: blockRotation)
            return Point(x: origin.x + offset.x, y: origin.y + offset.y)
        }()

        var spots: [Placed] = []
        for rowIndex in 0..<max(rows, 0) where !skipRows.contains(rowIndex) {
            let count = spotsPerRowByRow.map { rowIndex < $0.count ? $0[rowIndex] : 0 } ?? spotsPerRow
            guard count > 0 else { continue }
            // Laid out straight first, aisles widening the row, then bent.
            var offsets: [Double] = []
            var cursor = 0.0
            for spotIndex in 0..<count {
                offsets.append(cursor)
                cursor += spotSpacing
                if aisles.contains(spotIndex + 1) { cursor += spotSpacing * aisleWidth }
            }
            let rowWidth = cursor - spotSpacing
            let staggerOffset = rowIndex % 2 == 1 ? stagger * spotSpacing : 0
            for spotIndex in 0..<count where !skipSpots.contains("\(rowIndex):\(spotIndex)") {
                let lateral = offsets[spotIndex] - rowWidth / 2 + staggerOffset
                var depth = Double(rowIndex) * rowSpacing
                var localX = lateral
                if let radius0, radius0 > 0 {
                    // Concentric arcs about the focus; `lateral` is arc length.
                    let radius = radius0 + Double(rowIndex) * rowSpacing
                    let angle = lateral / radius
                    localX = radius * sin(angle)
                    depth = radius * cos(angle) - radius0
                }
                let turned = Self.rotate(localX, depth, by: blockRotation)
                let x = origin.x + turned.x
                let y = origin.y + turned.y
                let facing: Double = if let curveFocus {
                    Self.bearing(x: x, y: y, toward: curveFocus)
                } else if let faceToward {
                    Self.bearing(x: x, y: y, toward: faceToward)
                } else {
                    Self.normalized(blockRotation + 180)
                }
                spots.append(Placed(
                    id: "\(id)-\(rowIndex)-\(spotIndex)",
                    x: Self.rounded(x),
                    y: Self.rounded(y),
                    rotation: Self.rounded(facing)
                ))
            }
        }
        return spots
    }

    /// The block's own bearing: its rotation, or with an absolute centre the
    /// direction from that centre out to its origin.
    private static func blockRotation(origin: Point, curveCenter: Point?, rotation: Double?) -> Double {
        guard let focus = curveCenter else { return rotation ?? 0 }
        return atan2(-(origin.x - focus.x), origin.y - focus.y) * 180 / .pi
    }

    /// Clockwise in a y-down space, as SVG's `rotate()`.
    private static func rotate(_ x: Double, _ y: Double, by degrees: Double) -> (x: Double, y: Double) {
        guard degrees != 0 else { return (x, y) }
        let radians = degrees * .pi / 180
        return (x * cos(radians) - y * sin(radians), x * sin(radians) + y * cos(radians))
    }

    /// The rotation that turns a spot at `(x, y)` to face `target`.
    static func bearing(x: Double, y: Double, toward target: Point) -> Double {
        let degrees = atan2(-(target.x - x), target.y - y) * 180 / .pi
        return degrees <= -180 + 0.0005 ? 180 : degrees
    }

    /// A rotation in `(-180, 180]`.
    static func normalized(_ degrees: Double) -> Double {
        let wrapped = ((degrees + 180).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) - 180
        return wrapped <= -180 + 0.0005 ? 180 : wrapped
    }

    private static func rounded(_ value: Double) -> Double {
        // JavaScript's Math.round: halves round up, as the server stored them.
        (value * 1000 + 0.5).rounded(.down) / 1000
    }
}

/// The booked card's placeholder: the room's spots placed from its rules, in
/// the card's quiet tone, with the party's own lit — drawn by the card itself
/// (``SpotMapPartyPreview/placeholder()``) at the same framing the room will
/// take, so the room fades in over it with nothing moving.
struct BookedRoomOutline: Equatable {
    let room: SpotMapPartyPreview.Room
    let party: Set<String>

    /// Nil off a map, or when none of the viewer's spots is on it: the card
    /// then falls back to its bare shimmering box.
    init?(_ data: BookedRoomOutlineQuery.Data) {
        guard let spotMap = data.session?.spotMap else { return nil }
        let map = spotMap.map
        let assigned = Set(map.sections.filter { $0.assignment == "assigned" }.map { SpotIds.bare($0.id.rawValue) })
        let overrides = Dictionary(map.overrides.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        var spots: [SpotMapSpot] = []
        for block in map.blocks where assigned.contains(SpotIds.bare(block.section.id.rawValue)) {
            let rule = SpotBlockRule(block)
            for spot in rule.placed() {
                let moved = overrides[spot.id]
                spots.append(SpotMapSpot(
                    id: spot.id,
                    label: "",
                    number: "",
                    x: moved?.x ?? spot.x,
                    y: moved?.y ?? spot.y,
                    rotation: moved?.rotation ?? spot.rotation,
                    icon: block.icon,
                    cellWidth: block.spotSpacing,
                    cellDepth: block.rowSpacing,
                    wheelchair: (moved?.kind ?? block.kind) == "wheelchair",
                    // Badged as the room badges them, so nothing changes as it lands.
                    accessible: moved?.accessible ?? block.accessible,
                    companion: (moved?.kind ?? block.kind) == "companion",
                    state: .unavailable
                ))
            }
        }
        let party = Set(spotMap.viewerSpotIds.map { SpotIds.bare($0.rawValue) }).intersection(spots.map(\.id))
        guard !party.isEmpty else { return nil }
        let stage = map.stage.map {
            SeatMapStage(
                isScreen: $0.kind == "screen", label: $0.label?.nilIfBlank, x: $0.x, y: $0.y, width: $0.width, depth: $0.depth,
                rotation: $0.rotation, form: $0.form.flatMap(SeatMapStage.Form.init(rawValue:)) ?? .end,
                icon: $0.icon, labelDisplay: $0.labelDisplay ?? "text"
            ).partyStage
        }
        let markings = (map.elements ?? []).map {
            SpotMapMarking(kind: $0.kind, label: $0.label, x: $0.x, y: $0.y, width: $0.width, height: $0.height, rotation: $0.rotation)
        }
        room = SpotMapPartyPreview.Room(spots: spots, stage: stage, markings: markings)
        self.party = party
    }

    /// The card's placeholder.
    var preview: SpotMapPartyPreview {
        SpotMapPartyPreview(room: room, party: party, places: nil)
            .closeUp(opening: nil, label: "")
            .placeholder()
    }
}

extension SpotBlockRule {
    init(_ block: BookedRoomOutlineQuery.Data.Session.SpotMap.Map.Block) {
        self.init(
            id: SpotIds.bare(block.id.rawValue),
            rows: block.rows,
            spotsPerRow: block.spotsPerRow ?? 0,
            spotsPerRowByRow: block.spotsPerRowByRow,
            origin: block.origin,
            spotSpacing: block.spotSpacing,
            rowSpacing: block.rowSpacing,
            curveRadius: block.curveRadius,
            curveCenter: block.curveCenter,
            stagger: block.stagger,
            rotation: block.rotation,
            aisles: block.aisles,
            aisleWidth: block.aisleWidth,
            faceToward: block.faceToward,
            skipRows: block.skipRows,
            skipSpots: block.skipSpots
        )
    }
}

extension SessionBookingModel {
    /// The booked room's outline, read fresh (and kept for next time).
    static func bookedRoomOutline(host: VerticalsHost, sessionId: ID) async throws -> BookedRoomOutline? {
        BookedRoomOutline(try await host.client.run(BookedRoomOutlineQuery(sessionId: sessionId)))
    }

    /// The outline as last read, from the client's kept answers alone.
    @MainActor static func keptBookedRoomOutline(host: VerticalsHost, sessionId: ID) -> BookedRoomOutline? {
        host.client.cached(BookedRoomOutlineQuery(sessionId: sessionId)).flatMap(BookedRoomOutline.init)
    }
}
