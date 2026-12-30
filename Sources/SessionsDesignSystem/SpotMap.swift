import SwiftUI

// MARK: - Drawings

/// Which colour of a spot's state a part of its drawing takes: the body, or
/// the same colour a step deeper for a backrest, a frame, the handlebars.
public enum SpotIconTone: Sendable, Hashable { case body, detail }

/// One step of a part's outline, in the drawing's own units.
public enum SpotPathCommand: Sendable, Hashable {
    case move(Double, Double)
    case line(Double, Double)
    case quad(Double, Double, Double, Double)
    case cubic(Double, Double, Double, Double, Double, Double)
    case close
}

/// A filled primitive of a drawing, as the web's `SpotIconPart`.
public enum SpotIconPart: Sendable, Hashable {
    case rect(SpotIconTone, x: Double, y: Double, width: Double, height: Double, radius: Double)
    case circle(SpotIconTone, cx: Double, cy: Double, r: Double)
    case path(SpotIconTone, [SpotPathCommand])

    var tone: SpotIconTone {
        switch self {
        case .rect(let tone, _, _, _, _, _), .circle(let tone, _, _, _), .path(let tone, _): tone
        }
    }

    var path: Path {
        switch self {
        case .rect(_, let x, let y, let width, let height, let radius):
            Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius)
        case .circle(_, let cx, let cy, let r):
            Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        case .path(_, let commands):
            Path { path in
                for command in commands {
                    switch command {
                    case .move(let x, let y): path.move(to: CGPoint(x: x, y: y))
                    case .line(let x, let y): path.addLine(to: CGPoint(x: x, y: y))
                    case .quad(let x1, let y1, let x, let y):
                        path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
                    case .cubic(let x1, let y1, let x2, let y2, let x, let y):
                        path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
                    case .close: path.closeSubpath()
                    }
                }
            }
        }
    }
}

/// What a seat, a reformer or a bike looks like from above: the web map's
/// drawing (`spotIcons.ts`), generated into `SpotIconDrawings+Generated.swift`
/// so the two can't drift. Faces `+y` at rotation 0, centred on the origin in
/// a `width` × `depth` box.
public struct SpotIconDrawing: Sendable, Hashable {
    public let width: Double
    public let depth: Double
    /// Where the spot's number sits.
    public let label: CGPoint
    public let parts: [SpotIconPart]

    /// The scale that fits the drawing into the room its block gives a spot,
    /// keeping its proportions — the web's `spotIconScale`, unturned.
    func scale(cellWidth: Double, cellDepth: Double) -> Double {
        min(cellWidth * Self.fill / width, cellDepth * Self.fill / depth)
    }

    /// Draws the drawing upright, `size` points across its longer side,
    /// centred on `center` — how a stage's mark is drawn on the map and in
    /// its legend.
    public func draw(at center: CGPoint, size: Double, body: Color, detail: Color, in context: inout GraphicsContext) {
        var local = context
        local.translateBy(x: center.x, y: center.y)
        let scale = size / max(width, depth)
        local.scaleBy(x: scale, y: scale)
        for part in parts {
            local.fill(part.path, with: .color(part.tone == .body ? body : detail))
        }
    }
}

// MARK: - Stage marks

/// A stage's mark (`SpotMapStageIcon`: "instructor", "screen", "stage",
/// "podium", "dj") as a view, for the map's legend: the web's `StageIcon`, in
/// the stage label's ink.
public struct StageIconView: View {
    let drawing: SpotIconDrawing

    @Environment(\.brandTheme) private var brand

    /// Nil when `icon` isn't a mark this build knows.
    public init?(icon: String?) {
        guard let icon, let drawing = SpotIconDrawing.stageIcons[icon] else { return nil }
        self.drawing = drawing
    }

    public var body: some View {
        Canvas { context, size in
            let ink = SpotMapDrawing.stageInk(brand)
            drawing.draw(
                at: CGPoint(x: size.width / 2, y: size.height / 2),
                size: min(size.width, size.height),
                body: ink.body, detail: ink.detail, in: &context
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Spots

/// A spot as the map draws it, in the map's own units.
public struct SpotMapSpot: Identifiable, Sendable, Hashable {
    public enum State: Sendable, Hashable {
        /// Free to pick.
        case available
        /// The pick being made now.
        case selected
        /// Already this party's: context in a picker, not the choice.
        case owned
        /// Sold or held by someone else.
        case unavailable
        /// Never on sale (a house seat, a kill): barely there, so it doesn't
        /// read as one somebody else took.
        case withheld
    }

    public let id: String
    /// The whole label ("A4"), for VoiceOver and readouts.
    public let label: String
    /// What the drawing carries: the spot's number in its row ("4").
    public let number: String
    /// Where it is drawn: where it stands, unless it is crowded closer to
    /// the spot beside it than a seat is wide (``separated(_:)``).
    public internal(set) var x: Double
    public internal(set) var y: Double
    /// Degrees, as the web map turns a spot with its row.
    public let rotation: Double
    /// A `SpotIcon` name ("seat", "bike", …); nil draws a plain disc.
    public let icon: String?
    /// The room its block gives each spot: spot spacing across, row spacing deep.
    public let cellWidth: Double
    public let cellDepth: Double
    /// A wheelchair space: a square-ish space with the wheelchair drawn
    /// inside it, in place of a number.
    public let wheelchair: Bool
    /// A step-free seat (not itself a wheelchair space): its number, with
    /// the solid access badge on its corner.
    public var accessible: Bool = false
    /// A companion seat beside a wheelchair space: its number, with the
    /// outlined person badge on its corner.
    public var companion: Bool = false
    public var state: State
    /// The row's name as the map labels it ("E"); empty when not known. A
    /// close-up names the party's own lettered rows at their ends.
    public var rowLabel: String = ""
    /// The bare id of the section the spot is in: a row is a section's row.
    public var sectionId: String = ""
    /// The row's place in its block, stage-nearest first.
    public var rowIndex: Int = 0

    public init(
        id: String, label: String, number: String, x: Double, y: Double, rotation: Double, icon: String?,
        cellWidth: Double, cellDepth: Double, wheelchair: Bool, accessible: Bool = false, companion: Bool = false,
        state: State
    ) {
        self.id = id
        self.label = label
        self.number = number
        self.x = x
        self.y = y
        self.rotation = rotation
        self.icon = icon
        self.cellWidth = cellWidth
        self.cellDepth = cellDepth
        self.wheelchair = wheelchair
        self.accessible = accessible
        self.companion = companion
        self.state = state
    }
}

/// Spots crowded together in a row, drawn just far enough apart to clear
/// each other, every one at its own size: the web's `separateCrowdedSpots`.
/// A hand-moved seat, or a wheelchair space and its companion laid down as
/// blocks of their own half a pitch off the row, covered half its neighbour.
/// Each row whose neighbours are closer than ``separationShare`` of a cell is
/// spread along itself to that gap, by the least movement in all: the crowded
/// spots part, a neighbour makes room where it must, and the seats on the
/// row's grid stay where they are. A row with room everywhere is untouched.
public enum SpotMapRowSpacing {
    /// How close two neighbours may be drawn, as a share of their cells'
    /// width: a drawing fills ``SpotIconDrawing/fill`` of its cell, so this
    /// leaves a hairline between them.
    public static let separationShare = 0.92

    /// One spot as the spacing reads it: its centre, its row's facing in
    /// degrees, and its block's cell. A width of zero is a spot whose block
    /// isn't known, which is never moved.
    public struct Point: Sendable {
        public var x, y, rotation, width, depth: Double
        public init(x: Double, y: Double, rotation: Double, width: Double, depth: Double) {
            self.x = x
            self.y = y
            self.rotation = rotation
            self.width = width
            self.depth = depth
        }
    }

    /// Where each spot is drawn. A row is a chain of spots each less than a
    /// pitch and a half from the next and less than half a row deep off its
    /// axis, so the rows in front and behind are never pulled in.
    public static func positions(_ points: [Point]) -> [CGPoint] {
        var placed = points.map { CGPoint(x: $0.x, y: $0.y) }
        guard points.count > 1 else { return placed }
        func axis(_ point: Point) -> CGPoint {
            let turn = point.rotation * .pi / 180
            return CGPoint(x: cos(turn), y: sin(turn))
        }
        // Chain each spot to its row-mates, swept along x.
        let reach = (points.map(\.width).max() ?? 1) * 1.5
        var parent = Array(points.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while parent[index] != index {
                parent[index] = parent[parent[index]]
                index = parent[index]
            }
            return index
        }
        let order = points.indices.sorted { points[$0].x < points[$1].x }
        for (at, index) in order.enumerated() {
            let spot = points[index]
            guard spot.width > 0 else { continue }
            let along = axis(spot)
            for next in order[(at + 1)...] {
                let other = points[next]
                let dx = other.x - spot.x, dy = other.y - spot.y
                if dx >= reach { break }
                guard other.width > 0 else { continue }
                guard abs(dy * along.x - dx * along.y) < spot.depth / 2,
                      (dx * dx + dy * dy).squareRoot() < 1.5 * max(spot.width, other.width)
                else { continue }
                parent[root(next)] = root(index)
            }
        }
        var rows: [Int: [Int]] = [:]
        for index in order { rows[root(index), default: []].append(index) }

        for var row in rows.values where row.count > 1 {
            let along = axis(points[row[0]])
            func reach(_ index: Int) -> Double { points[index].x * along.x + points[index].y * along.y }
            row.sort { reach($0) != reach($1) ? reach($0) < reach($1) : $0 < $1 }
            // Each spot's distance along the row, and the least it may be.
            var at: [Double] = [0], least: [Double] = [0]
            var crowded = false
            for index in 1..<row.count {
                let a = points[row[index - 1]], b = points[row[index]]
                let gap = hypot(b.x - a.x, b.y - a.y)
                let room = separationShare * (a.width + b.width) / 2
                if gap < room - 1e-9 { crowded = true }
                at.append(at[index - 1] + gap)
                least.append(least[index - 1] + room)
            }
            guard crowded else { continue }
            let moved = leastMovement(zip(at, least).map { $0 - $1 })
            for index in row.indices {
                let shift = moved[index] + least[index] - at[index]
                guard abs(shift) >= 1e-6 else { continue }
                // Along the row where it stands: toward the next spot from the last.
                let from = points[row[max(0, index - 1)]], to = points[row[min(row.count - 1, index + 1)]]
                let length = hypot(to.x - from.x, to.y - from.y)
                let direction = length > 1e-9 ? CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length) : along
                let spot = points[row[index]]
                placed[row[index]] = CGPoint(x: spot.x + direction.x * shift, y: spot.y + direction.y * shift)
            }
        }
        return placed
    }

    /// The nondecreasing run nearest `values` in total distance: pool-adjacent-
    /// violators, each pool at its median (the middle of the two middle values
    /// for an even pool, so a row and its mirror image part alike).
    static func leastMovement(_ values: [Double]) -> [Double] {
        func median(_ pool: [Double]) -> Double {
            let sorted = pool.sorted(), middle = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
        }
        var pools: [(values: [Double], at: Double)] = []
        for value in values {
            pools.append(([value], value))
            while pools.count > 1, pools[pools.count - 2].at > pools[pools.count - 1].at {
                let last = pools.removeLast(), before = pools.removeLast()
                let merged = before.values + last.values
                pools.append((merged, median(merged)))
            }
        }
        return pools.flatMap { pool in pool.values.map { _ in pool.at } }
    }
}

extension SpotMapSpot {
    /// The spots with any crowded into one another drawn apart
    /// (``SpotMapRowSpacing``). Spots with room are returned as they were.
    public static func separated(_ spots: [SpotMapSpot]) -> [SpotMapSpot] {
        let placed = SpotMapRowSpacing.positions(spots.map {
            .init(x: $0.x, y: $0.y, rotation: $0.rotation, width: $0.cellWidth, depth: $0.cellDepth)
        })
        var separated = spots
        for index in separated.indices where placed[index].x != spots[index].x || placed[index].y != spots[index].y {
            separated[index].x = placed[index].x
            separated[index].y = placed[index].y
        }
        return separated
    }
}

/// The stage or screen the spots face, in map units.
public struct SpotMapStageShape: Sendable, Hashable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let depth: Double
    public let label: String
    /// Degrees it is turned about its centre, with `width` and `depth` along
    /// its own axes. Zero is square to the page.
    public let rotation: Double
    /// Its mark (`SpotMapStageIcon`), or nil.
    public var icon: String?
    /// `text`, `icon`, `both` or `none` (`SpotMapStageLabelDisplay`): `none`
    /// is the bare edge — a mirror wall — unlabelled and unkeyed.
    public var labelDisplay: String = "text"

    public init(
        x: Double, y: Double, width: Double, depth: Double, label: String, rotation: Double = 0,
        icon: String? = nil, labelDisplay: String? = nil
    ) {
        self.x = x
        self.y = y
        self.width = width
        self.depth = depth
        self.label = label
        self.rotation = rotation
        self.icon = icon
        self.labelDisplay = labelDisplay ?? "text"
    }

    /// The mark it draws in place of its name, when it shows one.
    public var mark: SpotIconDrawing? { SpotMapStageShape.mark(icon: icon, labelDisplay: labelDisplay) }

    /// A stage's mark when its display shows one: the same rule the web's
    /// `StageShape` and legend run.
    public static func mark(icon: String?, labelDisplay: String?) -> SpotIconDrawing? {
        guard let icon, ["icon", "both"].contains(labelDisplay ?? "text") else { return nil }
        return SpotIconDrawing.stageIcons[icon]
    }

    /// Drawn as a bare edge: no name, no mark, no legend entry.
    public var isEdge: Bool { labelDisplay == "none" }

    private var turned: (cosine: Double, sine: Double) {
        let radians = rotation * .pi / 180
        return (abs(cos(radians)), abs(sin(radians)))
    }

    /// Its box along the page's axes, after the rotation.
    var extentX: Double { width * turned.cosine + depth * turned.sine }
    var extentY: Double { width * turned.sine + depth * turned.cosine }
}

// MARK: - Room markings

/// A `SpotMapElement` the picker draws, in map units: the street outside
/// (`label`), a `wall` or an `entrance`. Centred on `x`/`y`, `width` along its
/// own axis, turned `rotation` degrees. The web's `MapElements`, with its
/// numbers.
public struct SpotMapMarking: Sendable, Hashable {
    public let kind: String
    public let label: String?
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let rotation: Double

    public init(kind: String, label: String?, x: Double, y: Double, width: Double, height: Double, rotation: Double = 0) {
        self.kind = kind
        self.label = label
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.rotation = rotation
    }

    /// Whether the picker draws it at all: the other kinds are left as empty room.
    public var isDrawn: Bool {
        switch kind {
        case "label": !(label ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        case "wall", "entrance": true
        default: false
        }
    }

    private var turned: (cosine: Double, sine: Double) {
        let radians = rotation * .pi / 180
        return (abs(cos(radians)), abs(sin(radians)))
    }

    /// Its box along the page's axes, after the rotation.
    public var extentX: Double { width * turned.cosine + height * turned.sine }
    public var extentY: Double { width * turned.sine + height * turned.cosine }

    /// What a screen reader hears for the room's drawn names: the streets
    /// outside, then an edge stage's name, as the web map reads them.
    public static func spokenNames(_ markings: [SpotMapMarking], stage: String?) -> String {
        (markings.compactMap { $0.kind == "label" ? $0.label?.trimmingCharacters(in: .whitespaces) : nil } + [stage].compactMap { $0 })
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// The largest a label is set, in map units: under the seat numbers, as on the web.
    public static let labelMaxFontSize = 0.26

    /// `rotation` turned into (-90, 90], so text drawn at it reads upright.
    public static func uprightRotation(_ rotation: Double) -> Double {
        var turned = (rotation.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        if turned > 180 { turned -= 360 }
        if turned > 90 { turned -= 180 }
        if turned <= -90 { turned += 180 }
        return turned
    }
}

// MARK: - View

/// A spot map to pick from, drawn the way the web's `SpotMapView` draws it:
/// each spot is its block's drawing (a seat, a bike, a mat), coloured part by
/// part from its state with the same mixes as the web, its number on top.
/// Fits the width it is given and scrolls sideways when the spots would get
/// too small to tap.
public struct SpotMapCanvas: View {
    let spots: [SpotMapSpot]
    let stage: SpotMapStageShape?
    /// The room around the spots: the street outside, walls, the way in.
    let markings: [SpotMapMarking]
    /// The part of the map to draw, in map units; nil fits every spot and
    /// the stage. A preview passes a window centred on the spots, which may
    /// cut the stage off at its edge.
    let framing: CGRect?
    let accessibilityLabel: String
    let spotAccessibilityLabel: (SpotMapSpot) -> String
    let onTap: (SpotMapSpot) -> Void
    /// The padding of the card or row the map sits in, which a zoomed map
    /// runs out over to its edges (``SpotMapZoomScroll``).
    let bleed: CGFloat

    @Environment(\.brandTheme) private var brand
    @State private var width: CGFloat = 320
    /// How far two fingers have drawn the map in: 1 is fitted. A framed
    /// preview never zooms.
    @State private var zoom: CGFloat = 1

    /// The smallest a spot is drawn before the map scrolls instead.
    private let minimumSpot: CGFloat = 26

    public init(
        spots: [SpotMapSpot],
        stage: SpotMapStageShape?,
        markings: [SpotMapMarking] = [],
        framing: CGRect? = nil,
        accessibilityLabel: String,
        spotAccessibilityLabel: @escaping (SpotMapSpot) -> String,
        bleed: CGFloat = 0,
        onTap: @escaping (SpotMapSpot) -> Void
    ) {
        self.bleed = bleed
        // Seats crowded closer than a seat's width drawn clear of each other.
        self.spots = SpotMapSpot.separated(spots)
        self.stage = stage
        self.markings = markings.filter(\.isDrawn)
        self.framing = framing
        self.accessibilityLabel = accessibilityLabel
        self.spotAccessibilityLabel = spotAccessibilityLabel
        self.onTap = onTap
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            canvas
            // A stage drawn as a mark is keyed with its name, as on the web.
            if let stage, let mark = StageIconView(icon: stage.mark == nil ? nil : stage.icon) {
                HStack(spacing: SessionsSpacing.xs) {
                    mark.frame(width: 14, height: 14)
                    Text(stage.label)
                }
                .font(SessionsTypography.caption)
                .foregroundStyle(Color.sessionsSubduedText)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var canvas: some View {
        if framing != nil {
            ScrollView(.horizontal, showsIndicators: false) { map(layout(zoom: 1)) }
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        } else {
            SpotMapZoomScroll(fittedHeight: layout(zoom: 1).size.height, zoom: $zoom, bleed: bleed) { map(layout(zoom: zoom)) }
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private func map(_ geometry: Geometry) -> some View {
        Canvas { context, _ in draw(in: &context, geometry: geometry) }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                if let spot = spot(at: location, geometry: geometry) { onTap(spot) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(accessibilityLabel)
            // The street outside and an edge stage are drawn, not
            // laid out, so they are read with the map.
            .accessibilityValue(SpotMapMarking.spokenNames(markings, stage: stage?.isEdge == true ? stage?.label : nil))
            .accessibilityChildren {
                // Every spot, so VoiceOver finds the taken ones too and
                // hears why, as the web map reads them.
                ForEach(spots) { spot in
                    if spot.state == .available || spot.state == .selected {
                        Button(spotAccessibilityLabel(spot)) { onTap(spot) }
                            .accessibilityAddTraits(spot.state == .selected ? .isSelected : [])
                    } else {
                        Text(spotAccessibilityLabel(spot))
                    }
                }
            }
    }

    // MARK: Geometry

    private struct Geometry {
        var minX: Double
        var minY: Double
        var scale: Double
        var size: CGSize
        /// How far two fingers have drawn the map in: 1 is fitted.
        var zoom: Double = 1
    }

    /// The map fitted to the width (or its framing), then drawn `zoom` times larger.
    private func layout(zoom: CGFloat) -> Geometry {
        if let framing, framing.width > 0, framing.height > 0 {
            let scale = Double(width) / framing.width
            return Geometry(
                minX: framing.minX, minY: framing.minY, scale: scale,
                size: CGSize(width: Double(width), height: framing.height * scale)
            )
        }
        let padding = 0.6
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for spot in spots {
            minX = min(minX, spot.x - spot.cellWidth * padding)
            maxX = max(maxX, spot.x + spot.cellWidth * padding)
            minY = min(minY, spot.y - spot.cellDepth * padding)
            maxY = max(maxY, spot.y + spot.cellDepth * padding)
        }
        if let stage {
            minX = min(minX, stage.x - stage.extentX / 2)
            maxX = max(maxX, stage.x + stage.extentX / 2)
            minY = min(minY, stage.y - stage.extentY / 2)
            maxY = max(maxY, stage.y + stage.extentY / 2)
        }
        for marking in markings {
            minX = min(minX, marking.x - marking.extentX / 2)
            maxX = max(maxX, marking.x + marking.extentX / 2)
            minY = min(minY, marking.y - marking.extentY / 2)
            maxY = max(maxY, marking.y + marking.extentY / 2)
        }
        guard minX.isFinite else { return Geometry(minX: 0, minY: 0, scale: 1, size: CGSize(width: width, height: 0)) }
        let extentX = max(maxX - minX, 1)
        let extentY = max(maxY - minY, 1)
        let cell = spots.map { min($0.cellWidth, $0.cellDepth) }.min() ?? 1
        let scale = max(Double(width) / extentX, Double(minimumSpot) / max(cell, 0.001)) * Double(zoom)
        return Geometry(
            minX: minX, minY: minY, scale: scale,
            size: CGSize(width: max(Double(width), extentX * scale), height: extentY * scale),
            zoom: Double(zoom)
        )
    }

    private func point(_ x: Double, _ y: Double, _ geometry: Geometry) -> CGPoint {
        CGPoint(x: (x - geometry.minX) * geometry.scale, y: (y - geometry.minY) * geometry.scale)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, geometry: Geometry) {
        for marking in markings {
            SpotMapDrawing.drawMarking(marking, at: point(marking.x, marking.y, geometry), scale: geometry.scale, in: &context, brand: brand)
        }
        if let stage, stage.isEdge {
            SpotMapDrawing.drawStageEdge(
                at: point(stage.x, stage.y, geometry), width: stage.width * geometry.scale, depth: stage.depth * geometry.scale,
                rotation: stage.rotation, in: &context, brand: brand
            )
        } else if let stage, stage.rotation != 0 {
            // At its angle, like the web: the canvas clips it at the window.
            let center = point(stage.x, stage.y, geometry)
            var turned = context
            turned.translateBy(x: center.x, y: center.y)
            turned.rotate(by: .degrees(stage.rotation))
            let rect = CGRect(
                x: -stage.width * geometry.scale / 2,
                y: -stage.depth * geometry.scale / 2,
                width: stage.width * geometry.scale,
                height: stage.depth * geometry.scale
            )
            turned.fill(Path(roundedRect: rect, cornerRadius: brand.radii.nested.sm), with: .color(brand.surfacePrimaryText.opacity(0.1)))
            if let mark = stage.mark {
                SpotMapDrawing.drawStageMark(mark, label: stage.label, labelDisplay: stage.labelDisplay, in: rect, scale: geometry.scale, context: &turned, brand: brand)
            } else {
                // Along the stage's longer side: an instructor's strip down the
                // side of a studio is deeper than it is wide, and a label laid
                // across it ran far past both edges.
                var labelContext = turned
                if stage.depth > stage.width * 1.5 {
                    labelContext.rotate(by: .degrees(-90))
                }
                labelContext.draw(
                    Text(stage.label.uppercased()).font(SessionsTypography.caption.weight(.semibold)).foregroundStyle(brand.surfacePrimaryTextSubdued),
                    at: .zero
                )
            }
        } else if let stage {
            let center = point(stage.x, stage.y, geometry)
            var rect = CGRect(
                x: center.x - stage.width * geometry.scale / 2,
                y: center.y - stage.depth * geometry.scale / 2,
                width: stage.width * geometry.scale,
                height: max(stage.depth * geometry.scale, 16)
            )
            if framing != nil {
                // Cut off at the window's edge, its label on what shows.
                rect = rect.intersection(CGRect(origin: .zero, size: geometry.size))
            }
            if !rect.isNull, rect.width > 0 {
                context.fill(Path(roundedRect: rect, cornerRadius: brand.radii.nested.sm), with: .color(brand.surfacePrimaryText.opacity(0.1)))
                if let mark = stage.mark {
                    SpotMapDrawing.drawStageMark(mark, label: stage.label, labelDisplay: stage.labelDisplay, in: rect, scale: geometry.scale, context: &context, brand: brand)
                } else {
                    // Along the longer side, as above.
                    var labelContext = context
                    labelContext.translateBy(x: rect.midX, y: rect.midY)
                    if rect.height > rect.width * 1.5 {
                        labelContext.rotate(by: .degrees(-90))
                    }
                    labelContext.draw(
                        Text(stage.label.uppercased()).font(SessionsTypography.caption.weight(.semibold)).foregroundStyle(brand.surfacePrimaryTextSubdued),
                        at: .zero
                    )
                }
            }
        }
        for spot in spots {
            SpotMapDrawing.draw(spot, at: point(spot.x, spot.y, geometry), scale: geometry.scale, zoom: geometry.zoom, in: &context, brand: brand)
        }
    }

    private func spot(at location: CGPoint, geometry: Geometry) -> SpotMapSpot? {
        var best: (SpotMapSpot, CGFloat)?
        for spot in spots where spot.state == .available || spot.state == .selected {
            let center = point(spot.x, spot.y, geometry)
            let reach = max(min(spot.cellWidth, spot.cellDepth) * geometry.scale * 0.6, 14)
            let distance = hypot(center.x - location.x, center.y - location.y)
            if distance <= reach, distance < (best?.1 ?? .infinity) { best = (spot, distance) }
        }
        return best?.0
    }
}

/// One spot as every native map draws it — the staff sheet's `SpotMapCanvas`
/// and the buyer apps' seat picker alike — so a seat looks the same wherever a
/// person picks it, and the same as on the web.
public enum SpotMapDrawing {
    /// The web's state mixes (`SpotMapView.module.css`): a free spot rests in
    /// the map's neutral ink a quarter strength over the surface, a step
    /// deeper for detail — never a tint of the accent, which on a red brand
    /// made the whole room read as picked; the pick is the full accent, the
    /// only strong colour on the map; the party's own seats a deeper accent;
    /// a taken spot the ink fainter still, below the free seats' grey, so the
    /// two can't be confused. Android's `spotMapColors` mixes the same.
    public static func colors(_ state: SpotMapSpot.State, brand: BrandTheme) -> (body: Color, detail: Color, ink: Color) {
        let surface = brand.surfacePrimaryBackground
        let accent = brand.accentColor
        let text = brand.surfacePrimaryText
        // The web's `--_qui-spot-ink`: the text with a quarter of the accent,
        // so taken seats sit in the room's colour family, not a cold grey.
        let mapInk = text.mix(with: accent, by: 0.25)
        switch state {
        case .available:
            return (surface.mix(with: mapInk, by: 0.24), surface.mix(with: mapInk, by: 0.44), mapInk.mix(with: text, by: 0.74))
        case .selected:
            return (accent, accent.mix(with: .black, by: 0.28), brand.accentOnColor)
        case .owned:
            return (text.mix(with: accent, by: 0.58), text.mix(with: accent, by: 0.42), surface)
        case .unavailable:
            return (surface.mix(with: mapInk, by: 0.09), surface.mix(with: mapInk, by: 0.15), mapInk.opacity(0.36))
        case .withheld:
            return (surface.mix(with: mapInk, by: 0.05), surface.mix(with: mapInk, by: 0.09), mapInk.opacity(0.32))
        }
    }

    /// Draws `spot` centred on `center`, `scale` points to a map unit: its
    /// block's drawing turned with its row (a disc when the block has none, a
    /// wheelchair mark for a space), the number upright on top when there is
    /// room for it to read.
    /// Where an occupant's face sits on `spot`, relative to its centre on
    /// screen, and how big: the web's `occupantPlacement`. On a long drawing
    /// whose number sits off its middle (a reformer, a bench) the face takes
    /// the far end, sized to the short side, and the number keeps its place;
    /// on a seat or a dot the face takes the number's place, as large as
    /// fits.
    public static func occupantPlacement(_ spot: SpotMapSpot, scale mapScale: Double) -> (offset: CGPoint, diameter: CGFloat) {
        let turn = CGAffineTransform(rotationAngle: spot.rotation * .pi / 180)
        guard let drawing = spot.icon.flatMap({ SpotIconDrawing.all[$0] }), !spot.wheelchair else {
            return (.zero, min(spot.cellWidth, spot.cellDepth) * SpotIconDrawing.fill * mapScale * 0.98)
        }
        let scale = drawing.scale(cellWidth: spot.cellWidth, cellDepth: spot.cellDepth) * mapScale
        let width = drawing.width * scale
        let depth = drawing.depth * scale
        let label = CGPoint(x: drawing.label.x * scale, y: drawing.label.y * scale)
        let long = max(width, depth)
        let short = min(width, depth)
        if long >= short * 1.8, hypot(label.x, label.y) >= short * 0.45 {
            let far = CGPoint(x: -label.x, y: -label.y).applying(turn)
            return (far, short * 1.1)
        }
        return (label.applying(turn), short * 0.98)
    }

    public static func draw(
        _ spot: SpotMapSpot,
        at center: CGPoint,
        scale mapScale: Double,
        zoom: Double = 1,
        in context: inout GraphicsContext,
        brand: BrandTheme
    ) {
        let (body, detail, ink) = colors(spot.state, brand: brand)
        // A seat already yours, while picking more, is striped as the web
        // picker stripes it: never mistaken for the seat being picked.
        let stripe = spot.state == .owned ? brand.surfacePrimaryBackground.mix(with: body, by: 0.8) : nil
        let stripePitch = spot.cellWidth * ownedStripeShare * mapScale
        let drawing = spot.icon.flatMap { SpotIconDrawing.all[$0] }
        var local = context
        local.translateBy(x: center.x, y: center.y)
        local.rotate(by: .degrees(spot.rotation))
        let labelPoint: CGPoint
        let labelRoom: Double
        if let drawing, !spot.wheelchair {
            let scale = drawing.scale(cellWidth: spot.cellWidth, cellDepth: spot.cellDepth) * mapScale
            var icon = local
            icon.scaleBy(x: scale, y: scale)
            for part in drawing.parts {
                icon.fill(part.path, with: .color(part.tone == .body ? body : detail))
                if let stripe, part.tone == .body {
                    stripes(part.path, pitch: stripePitch / scale, tone: stripe, in: icon)
                }
            }
            labelPoint = CGPoint(x: drawing.label.x * scale, y: drawing.label.y * scale)
            // A narrow drawing like a bike still has its whole cell for the number.
            labelRoom = max(drawing.width * scale, min(spot.cellWidth, spot.cellDepth) * SpotIconDrawing.fill * mapScale)
        } else {
            let radius = min(spot.cellWidth, spot.cellDepth) * SpotIconDrawing.fill / 2 * mapScale
            let box = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
            // A wheelchair space is a space, not a seat: square-ish corners at
            // every zoom, as the web draws it, with the wheelchair inside.
            let disc = spot.wheelchair
                ? Path(roundedRect: box, cornerRadius: radius * 2 * wheelchairCornerShare)
                : Path(ellipseIn: box)
            local.fill(disc, with: .color(body))
            if let stripe { stripes(disc, pitch: stripePitch, tone: stripe, in: local) }
            labelPoint = .zero
            labelRoom = radius * 2
        }
        // Upright whichever way its row turns, like the number.
        local.rotate(by: .degrees(-spot.rotation))
        let upright = labelPoint.applying(CGAffineTransform(rotationAngle: spot.rotation * .pi / 180))
        // A wheelchair space carries the wheelchair, in the number's own ink
        // so it reads on every state's fill, and its number under it when
        // there's room for one, as a seat shows its own: the web's
        // `WHEELCHAIR_SPACE_NUMBERED`.
        if spot.wheelchair {
            if !spot.number.isEmpty, labelRoom * 0.42 >= 8 {
                let numbered = spaceNumbered
                SpotMapAccessGlyph.wheelchair.draw(
                    at: CGPoint(x: upright.x, y: upright.y - labelRoom * numbered.glyphRaise),
                    side: labelRoom * numbered.glyph, color: ink, stroke: SpotMapAccessGlyph.spaceStroke, in: &local
                )
                let size = min(13, labelRoom * numbered.number, labelRoom * 0.9 / (Double(spot.number.count) * 0.6))
                local.draw(
                    Text(spot.number)
                        .font(.system(size: size, weight: .semibold))
                        .foregroundStyle(ink),
                    at: CGPoint(x: upright.x, y: upright.y + labelRoom * numbered.numberDrop)
                )
            } else {
                SpotMapAccessGlyph.wheelchair.draw(
                    at: upright, side: labelRoom * wheelchairGlyphShare, color: ink, stroke: SpotMapAccessGlyph.spaceStroke, in: &local
                )
            }
            return
        }
        // A number squeezed under 8pt reads as noise; the map's own
        // accessibility children still name every spot.
        // The size rule is `SpotMapFit`'s, shared with Android and the web.
        if !spot.number.isEmpty, let size = SpotMapFit.seatNumberSize(labelRoom: labelRoom) {
            local.draw(
                Text(spot.number)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(ink),
                at: upright
            )
        }
        // A step-free or companion seat keeps its number and wears its badge
        // on the top-right corner, as the web does.
        if spot.accessible || spot.companion {
            let (radius, inset) = accessBadge(room: labelRoom, zoom: zoom)
            // On a seat that can't be had the badge recedes with it: mixed
            // into the seat rather than drawn see-through, so the seat's
            // backrest doesn't show through the disc.
            let faded = spot.state == .unavailable || spot.state == .withheld
            drawAccessBadge(
                companion: spot.companion,
                at: CGPoint(x: upright.x + labelRoom / 2 - inset, y: upright.y - labelRoom / 2 + inset),
                radius: radius,
                ink: faded ? body.mix(with: Self.ink(brand), by: 0.45) : ink,
                ground: body,
                in: &local
            )
        }
    }

    /// The access badge's radius on a seat `room` points across, and how far
    /// in from the corner of that room its centre sits. Small, it is the
    /// web's: a third of the seat, straddling the corner so it clears the
    /// number. Drawn big (a full-width picker, a staff sheet) it stops at a
    /// small icon's size and slides in to sit wholly on the seat's corner,
    /// where it no longer spills over the row ahead or the seat beside it.
    /// The cap is the map's fitted size: a map pinched `zoom` times larger
    /// grows its badges with it, so zooming in to find the step-free row
    /// makes them bigger too.
    public static func accessBadge(room: Double, zoom: Double = 1) -> (radius: Double, inset: Double) {
        let natural = room * badgeShare
        let radius = min(natural, badgeMaxRadius * max(zoom, 1))
        return (radius, min(radius, radius * 0.4 + (natural - radius)))
    }

    /// The step-free badge (a solid disc in the seat's own number ink, the
    /// wheelchair and a ring in the seat's colour) or, for a companion seat,
    /// the same badge turned inside out (a disc in the seat's colour, an ink
    /// ring, a person in ink). A solid disc and a hollow one tell apart at any
    /// size, where the two glyphs alone don't. In the seat's own two colours,
    /// it reads as a mark on the seat rather than a sticker over it.
    public static func drawAccessBadge(
        companion: Bool, at center: CGPoint, radius: Double, ink: Color, ground: Color,
        in context: inout GraphicsContext
    ) {
        let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.fill(disc, with: .color(companion ? ground : ink))
        context.stroke(disc, with: .color(companion ? ink : ground), lineWidth: max(1, radius * (companion ? 0.22 : 0.18)))
        (companion ? SpotMapAccessGlyph.companion : .wheelchair).draw(
            at: center, side: radius * 2 * 0.72, color: companion ? ink : ground, stroke: SpotMapAccessGlyph.badgeStroke, in: &context
        )
    }

    /// The badge's radius as a share of the seat's width: the web's 0.27 on
    /// a 0.86 seat.
    public static let badgeShare = 0.27 / 0.86

    /// The largest a badge is drawn, in points: a small icon's 14pt across.
    public static let badgeMaxRadius = 7.0

    /// How much of a wheelchair space's side the wheelchair in it fills: the
    /// web's `WHEELCHAIR_GLYPH_SHARE`. Enough to name the space at a glance,
    /// with a margin that keeps it from reading as a road sign.
    public static let wheelchairGlyphShare = 0.56

    /// A wheelchair space with its number, as shares of its side: the
    /// wheelchair smaller and raised, the number under it — the web's
    /// `WHEELCHAIR_SPACE_NUMBERED`.
    public static let spaceNumbered = (glyph: 0.42, glyphRaise: 0.16, number: 0.34, numberDrop: 0.25)

    /// A wheelchair space's corner radius, as a share of its side: the web's
    /// `WHEELCHAIR_CORNER_SHARE`.
    public static let wheelchairCornerShare = 0.22

    /// A stage mark's two inks: the stage label's (the map ink at 62%) for
    /// its body and a step lighter for detail, as the web's `.StageIconBody`
    /// and `.StageIconDetail`.
    public static func stageInk(_ brand: BrandTheme) -> (body: Color, detail: Color) {
        let mapInk = brand.surfacePrimaryText.mix(with: brand.accentColor, by: 0.25)
        return (mapInk.opacity(0.62), mapInk.opacity(0.3))
    }

    /// The largest a stage's mark is drawn, in map units: one spot pitch, a
    /// little under the spots themselves — the web's `STAGE_ICON_MAX_SIZE`.
    /// A mark scaled to the stage drew a studio's instructor bigger than
    /// every bike in the room, and the mark is a key, not a picture.
    public static let stageIconMaxSize = 0.8

    /// How big to draw a stage's mark, in map units: as much of the stage's
    /// shorter side as leaves a margin, but never bigger than a spot. The
    /// web's `stageIconSize`.
    public static func stageIconSize(width: Double, depth: Double) -> Double {
        max(0, min(min(width, depth) * 0.72, stageIconMaxSize))
    }

    /// Draws a stage's mark centred in `rect` (the stage, in points), with
    /// its name under it for `both` when the name fits whole — never cut
    /// short, since the legend carries it. The web's `StageShape`. `scale`
    /// is points per map unit, so the mark is capped at a spot's size.
    public static func drawStageMark(
        _ mark: SpotIconDrawing,
        label: String,
        labelDisplay: String,
        in rect: CGRect,
        scale: Double,
        context: inout GraphicsContext,
        brand: BrandTheme
    ) {
        let ink = stageInk(brand)
        let side = min(rect.width, rect.height)
        let fontSize = max(side * 0.16, 9)
        let caption = Text(label.uppercased()).font(.system(size: fontSize, weight: .bold)).tracking(fontSize * 0.08)
        let resolved = context.resolve(caption.foregroundStyle(ink.body))
        let captionSize = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
        let showsCaption = labelDisplay == "both" && captionSize.width <= rect.width * 0.86 && side * 0.45 + captionSize.height * 1.2 <= side * 0.95
        let markSide = scale > 0 ? stageIconSize(width: rect.width / scale, depth: rect.height / scale) * scale : side * 0.72
        let size = markSide * (showsCaption ? 0.62 : 1)
        let centerY = showsCaption ? rect.midY - captionSize.height * 0.6 : rect.midY
        mark.draw(at: CGPoint(x: rect.midX, y: centerY), size: size, body: ink.body, detail: ink.detail, in: &context)
        if showsCaption {
            context.draw(resolved, at: CGPoint(x: rect.midX, y: centerY + size / 2 + captionSize.height * 0.6))
        }
    }

    /// The map's own ink, `--_qui-spot-ink` on the web: the text with a
    /// quarter of the accent.
    public static func ink(_ brand: BrandTheme) -> Color {
        brand.surfacePrimaryText.mix(with: brand.accentColor, by: 0.25)
    }

    /// The condensed stage (`labelDisplay: none`): a round-ended bar in the
    /// map's ink at 28%, never thinner than a hairline. The web's `.StageEdge`.
    public static func drawStageEdge(
        at center: CGPoint, width: Double, depth: Double, rotation: Double,
        in context: inout GraphicsContext, brand: BrandTheme
    ) {
        let w = max(width, 2)
        let h = max(depth, 2)
        var turned = context
        turned.translateBy(x: center.x, y: center.y)
        turned.rotate(by: .degrees(rotation))
        let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        turned.fill(Path(roundedRect: rect, cornerRadius: min(w, h) / 2), with: .color(ink(brand).opacity(0.28)))
    }

    /// Draws a room marking centred on `center` (in points), `scale` points
    /// to the map unit: a label as small capitals between two hairlines, a
    /// wall as a hairline bar, an entrance as a dashed threshold. Quiet on
    /// purpose — it orients, it never competes with the spots.
    public static func drawMarking(
        _ marking: SpotMapMarking, at center: CGPoint, scale: Double,
        in context: inout GraphicsContext, brand: BrandTheme
    ) {
        let mapInk = ink(brand)
        let half = marking.width * scale / 2
        var turned = context
        turned.translateBy(x: center.x, y: center.y)
        switch marking.kind {
        case "wall":
            turned.rotate(by: .degrees(marking.rotation))
            let h = max(marking.height * scale, 1)
            turned.fill(Path(CGRect(x: -half, y: -h / 2, width: half * 2, height: h)), with: .color(mapInk.opacity(0.22)))
        case "entrance":
            turned.rotate(by: .degrees(marking.rotation))
            var line = Path()
            line.move(to: CGPoint(x: -half, y: 0))
            line.addLine(to: CGPoint(x: half, y: 0))
            turned.stroke(line, with: .color(mapInk.opacity(0.4)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        case "label":
            let text = (marking.label ?? "").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return }
            turned.rotate(by: .degrees(SpotMapMarking.uprightRotation(marking.rotation)))
            // The web's size in map units, held to what a caption reads at on a phone.
            var fontSize = min(max(min(SpotMapMarking.labelMaxFontSize, marking.height * 0.7) * scale, 9), 12)
            var shown = text
            func resolve(_ size: Double) -> GraphicsContext.ResolvedText {
                turned.resolve(
                    Text(shown.uppercased()).font(.system(size: size, weight: .semibold)).tracking(size * 0.14)
                        .foregroundStyle(mapInk.opacity(0.62))
                )
            }
            var resolved = resolve(fontSize)
            var measured = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
            if measured.width > half * 2 * 0.9, measured.width > 0 {
                fontSize = max(8, fontSize * half * 2 * 0.9 / measured.width)
                resolved = resolve(fontSize)
                measured = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
                // Still too long at the smallest size: let it run on past the
                // marking's ends — the room's edge it labels is clear there —
                // up to half its length again before cutting it back, so a
                // small drawing still reads "HARBOUR STREET", not "HARBOUR STRE…".
                let runOn = half * 2 * 1.5
                var characters = Array(text)
                while measured.width > runOn, characters.count > 1 {
                    characters.removeLast()
                    shown = String(characters).trimmingCharacters(in: .whitespaces) + "…"
                    resolved = resolve(fontSize)
                    measured = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
                }
            }
            let ruleStart = min(half, measured.width / 2 + fontSize * 0.6)
            if half - ruleStart >= fontSize {
                var rules = Path()
                rules.move(to: CGPoint(x: -half, y: 0))
                rules.addLine(to: CGPoint(x: -ruleStart, y: 0))
                rules.move(to: CGPoint(x: ruleStart, y: 0))
                rules.addLine(to: CGPoint(x: half, y: 0))
                turned.stroke(rules, with: .color(mapInk.opacity(0.28)), lineWidth: 1)
            }
            turned.draw(resolved, at: .zero)
        default:
            return
        }
    }

    /// One light and one dark stripe of an owned seat, as a share of the
    /// seat's pitch — the web's `OWNED_STRIPE_SHARE`, so the stripe keeps its
    /// share of a seat at every scale.
    static let ownedStripeShare = 0.25

    /// Light bands half a `pitch` wide across `path`, at 45°.
    private static func stripes(_ path: Path, pitch: Double, tone: Color, in context: GraphicsContext) {
        guard pitch > 0 else { return }
        var clipped = context
        clipped.clip(to: path)
        let bounds = path.boundingRect
        let reach = hypot(bounds.width, bounds.height) / 2 + pitch
        clipped.translateBy(x: bounds.midX, y: bounds.midY)
        clipped.rotate(by: .degrees(45))
        var bands = Path()
        var x = -reach
        while x < reach {
            bands.addRect(CGRect(x: x, y: -reach, width: pitch / 2, height: reach * 2))
            x += pitch
        }
        clipped.fill(bands, with: .color(tone))
    }
}

/// The two access marks, on the web's 24-unit grid (`SpotMapView`'s
/// `WheelchairPaths` / `CompanionPaths`, Android's `AccessGlyph`): a head and
/// a stroked body, so every client draws the same wheelchair and the same
/// person, at every size.
public enum SpotMapAccessGlyph: Sendable {
    case wheelchair, companion

    /// A badge's strokes, in grid units: the web's `.AccessibleGlyph`.
    public static let badgeStroke = 2.6
    /// A wheelchair space's, a touch heavier: the web's `.SpaceGlyph`.
    public static let spaceStroke = 2.8

    /// The head: centre and radius.
    private var head: (x: Double, y: Double, r: Double) {
        switch self {
        case .wheelchair: (11, 4, 2.4)
        case .companion: (12, 7.2, 3.4)
        }
    }

    /// The stroked body, on the 24-unit grid.
    var body: Path {
        Path { path in
            switch self {
            case .wheelchair:
                // M11 8V14h6v5.5h2.2 — the upright back, the seat, the leg
                // straight down and the foot.
                path.move(to: CGPoint(x: 11, y: 8))
                path.addLine(to: CGPoint(x: 11, y: 14))
                path.addLine(to: CGPoint(x: 17, y: 14))
                path.addLine(to: CGPoint(x: 17, y: 19.5))
                path.addLine(to: CGPoint(x: 19.2, y: 19.5))
                // M11 10.5h4 — the arm.
                path.move(to: CGPoint(x: 11, y: 10.5))
                path.addLine(to: CGPoint(x: 15, y: 10.5))
                // A5.5 5.5 0 1 0 14.71 20.04 from 12.38 11.33 — the wheel,
                // round the back and under, open where the seat meets it.
                let center = CGPoint(x: 10.5, y: 16.5)
                path.move(to: CGPoint(x: 12.38, y: 11.33))
                path.addArc(center: center, radius: 5.5, startAngle: .degrees(-70), endAngle: .degrees(40), clockwise: true)
            case .companion:
                // M5.5 20.5a6.5 6.5 0 0 1 13 0 — the shoulders.
                path.move(to: CGPoint(x: 5.5, y: 20.5))
                path.addArc(center: CGPoint(x: 12, y: 20.5), radius: 6.5, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            }
        }
    }

    /// Draws the mark `side` points across, centred on `center`, its strokes
    /// `stroke` grid units wide.
    public func draw(at center: CGPoint, side: Double, color: Color, stroke: Double, in context: inout GraphicsContext) {
        guard side > 0 else { return }
        var local = context
        let scale = side / 24
        local.translateBy(x: center.x - 12 * scale, y: center.y - 12 * scale)
        local.scaleBy(x: scale, y: scale)
        let head = head
        local.fill(Path(ellipseIn: CGRect(x: head.x - head.r, y: head.y - head.r, width: head.r * 2, height: head.r * 2)), with: .color(color))
        local.stroke(body, with: .color(color), style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
    }
}
