import CoreGraphics
import Foundation

/// A lettered row's name where the map draws it: "E" at one end of row E.
public struct SpotMapRowLabel: Sendable, Hashable {
    /// The row: its section and its name, `<sectionId>|<rowLabel>`.
    public let key: String
    /// The row's letter.
    public let label: String
    public let x: Double
    public let y: Double

    public init(key: String, label: String, x: Double, y: Double) {
        self.key = key
        self.label = label
        self.x = x
        self.y = y
    }
}

/// Where a lettered row's name goes at each of its ends — the web's
/// `rowLabelLayout.ts`.
///
/// The natural place is a seat-step past the row's last seat, continuing the
/// row's own line. In a curved house that is a ragged place, so per block and
/// per side the letters are laid on one smooth curve fit through their
/// natural points, pushed out only as far as every letter needs to clear its
/// row, and each letter slid along its own row's line most of the way to it.
public enum SpotMapRowLabels {
    /// How far past a row's end seat its letter sits, in seat pitches.
    static let gap = 0.95
    /// The closest a letter may come to its row's end seat, to line up.
    static let minGap = 0.75
    /// The furthest, in seat pitches, a letter is slid to meet the curve.
    static let maxSlide = 2.5
    /// How much of the way to the curve each letter goes.
    static let align = 0.6
    /// The letters' size, in map units: the web's `.RowEndLabel` 0.44px.
    public static let size = 0.44
    /// Half a letter's footprint, in map units: the web's `ROW_LABEL_HALF_SIZE`.
    public static let halfSize = 0.3

    /// The row key the labels use: `<sectionId>|<rowLabel>`.
    public static func key(_ spot: SpotMapSpot) -> String {
        "\(spot.sectionId)|\(spot.rowLabel)"
    }

    /// Every lettered row's name at both of its ends — the web's
    /// `rowEndLabels`. Only rows named with letters: numbered rows would read
    /// as seat numbers. The ends are found along the row itself, across the
    /// way its seats face, so a curved row labels its true ends.
    public static func rowEnds(_ spots: [SpotMapSpot], pitch: Double) -> [SpotMapRowLabel] {
        var order: [String] = []
        var rows: [String: [SpotMapSpot]] = [:]
        for spot in spots where spot.rowLabel.contains(where: \.isLetter) {
            let key = key(spot)
            if rows[key] == nil { order.append(key) }
            rows[key, default: []].append(spot)
        }
        var layoutRows: [Row] = []
        var labelOf: [String: String] = [:]
        for key in order {
            guard let row = rows[key], row.count >= 2 else { continue }
            let middle = row[row.count / 2]
            let radians = middle.rotation * .pi / 180
            let across = Point(x: cos(radians), y: sin(radians))
            let along = { (spot: SpotMapSpot) in spot.x * across.x + spot.y * across.y }
            let ordered = row.sorted { along($0) < along($1) }
            let last = ordered.count - 1
            // Rows of one block line up together; a hand-drawn spot has no
            // block, so its row lines up with its section's loose rows.
            labelOf[key] = middle.rowLabel
            layoutRows.append(Row(
                key: key,
                group: "\(middle.sectionId)|\(blockId(middle.id) ?? "")",
                rowIndex: middle.rowIndex,
                rotation: middle.rotation,
                ends: [
                    End(end: Point(ordered[0]), next: Point(ordered[1])),
                    End(end: Point(ordered[last]), next: Point(ordered[last - 1])),
                ]
            ))
        }
        return layout(layoutRows, gap: pitch * gap, minGap: pitch * minGap).compactMap { placement in
            labelOf[placement.key].map { SpotMapRowLabel(key: placement.key, label: $0, x: placement.x, y: placement.y) }
        }
    }

    /// The typical step between neighbouring spots along a row — the web's
    /// `spotPitchOf`: the median gap, row by row. 1 with no row of two.
    public static func pitch(_ spots: [SpotMapSpot]) -> Double {
        var rows: [String: [SpotMapSpot]] = [:]
        for spot in spots {
            rows["\(spot.sectionId)\u{0}\(spot.rowLabel)", default: []].append(spot)
        }
        var gaps: [Double] = []
        for row in rows.values where row.count >= 2 {
            let sorted = row.sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
            for index in 1..<sorted.count {
                gaps.append(hypot(sorted[index].x - sorted[index - 1].x, sorted[index].y - sorted[index - 1].y))
            }
        }
        guard !gaps.isEmpty else { return 1 }
        gaps.sort()
        return gaps[gaps.count / 2]
    }

    /// A block seat's block: its id is `<blockId>-<rowIndex>-<spotIndex>`.
    static func blockId(_ id: String) -> String? {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count >= 3, Int(parts[parts.count - 1]) != nil, Int(parts[parts.count - 2]) != nil else { return nil }
        return parts.dropLast(2).joined(separator: "-")
    }

    // MARK: - Layout

    struct Point: Hashable {
        var x: Double
        var y: Double

        init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        init(_ spot: SpotMapSpot) {
            self.init(x: spot.x, y: spot.y)
        }
    }

    struct End {
        /// The row's outermost seat on this side.
        let end: Point
        /// The seat next to it, which gives the row's direction at its end.
        let next: Point
    }

    struct Row {
        let key: String
        /// Rows sharing a group are aligned together: one block of a section.
        let group: String
        /// Stage-nearest first within the group.
        let rowIndex: Int
        /// The row's middle seat's rotation, in degrees: the row runs along it.
        let rotation: Double
        /// Both ends, the start of the row first.
        let ends: [End]
    }

    struct Placement {
        let key: String
        let side: Int
        let x: Double
        let y: Double
    }

    private struct Candidate {
        let key: String
        let natural: Point
        /// The closest the letter may sit: `minGap` past the end seat.
        let nearest: Point
        /// Unit vector continuing the row outward past its end seat.
        let outward: Point
    }

    static func layout(_ rows: [Row], gap: Double, minGap: Double) -> [Placement] {
        var order: [String] = []
        var groups: [String: [Row]] = [:]
        for row in rows {
            if groups[row.group] == nil { order.append(row.group) }
            groups[row.group, default: []].append(row)
        }
        var placements: [Placement] = []
        for name in order {
            guard var group = groups[name] else { continue }
            group.sort { $0.rowIndex < $1.rowIndex }
            // The block's own frame, from its front row: `along` runs down
            // the row, `depth` from the stage back.
            let radians = group[0].rotation * .pi / 180
            let along = Point(x: cos(radians), y: sin(radians))
            let depth = Point(x: -along.y, y: along.x)
            for side in 0...1 {
                let out = side == 0 ? Point(x: -along.x, y: -along.y) : along
                let candidates = group.map { row -> Candidate in
                    let end = row.ends[side].end
                    let next = row.ends[side].next
                    let dx = end.x - next.x
                    let dy = end.y - next.y
                    let length = hypot(dx, dy) == 0 ? 1 : hypot(dx, dy)
                    let outward = Point(x: dx / length, y: dy / length)
                    return Candidate(
                        key: row.key,
                        natural: Point(x: end.x + outward.x * gap, y: end.y + outward.y * gap),
                        nearest: Point(x: end.x + outward.x * minGap, y: end.y + outward.y * minGap),
                        outward: outward
                    )
                }
                let placed = alignOnCurve(candidates, out: out, depth: depth, gap: gap, give: gap - minGap)
                for (index, point) in placed.enumerated() {
                    placements.append(Placement(key: candidates[index].key, side: side, x: point.x, y: point.y))
                }
            }
        }
        return placements
    }

    private static func alignOnCurve(_ candidates: [Candidate], out: Point, depth: Point, gap: Double, give: Double) -> [Point] {
        let natural = candidates.map(\.natural)
        guard candidates.count >= 2 else { return natural }
        let outOf = { (point: Point) in point.x * out.x + point.y * out.y }
        let depthOf = { (point: Point) in point.x * depth.x + point.y * depth.y }
        // Rows that steer the curve. One that would travel too far to meet it
        // is dropped and the curve refit, until everything left sits close.
        var steering = Array(candidates.indices)
        while true {
            guard steering.count >= 2 else { return natural }
            let curve = fitEnvelope(steering.map { index in
                (depth: depthOf(natural[index]), out: outOf(natural[index]), floor: outOf(candidates[index].nearest))
            })
            let slides = candidates.indices.map { index in
                steering.contains(index)
                    ? slideOnto(candidates[index], curve: curve, outOf: outOf, depthOf: depthOf, give: give)
                    : 0
            }
            var worst = -1
            for index in steering where slides[index] > maxSlide * gap {
                if worst < 0 || slides[index] > slides[worst] { worst = index }
            }
            if worst >= 0 {
                steering.removeAll { $0 == worst }
                continue
            }
            return candidates.indices.map { index in
                let candidate = candidates[index]
                return Point(
                    x: candidate.natural.x + candidate.outward.x * slides[index] * align,
                    y: candidate.natural.y + candidate.outward.y * slides[index] * align
                )
            }
        }
    }

    /// How far along its row's outward direction a letter slides to meet the
    /// curve, re-reading the curve at the new depth a couple of times.
    private static func slideOnto(
        _ candidate: Candidate,
        curve: (Double) -> Double,
        outOf: (Point) -> Double,
        depthOf: (Point) -> Double,
        give: Double
    ) -> Double {
        let rate = outOf(candidate.outward)
        // A row whose end runs more across the curve than toward it can't
        // meet it by sliding; leave it where it is.
        guard rate >= 0.3 else { return 0 }
        var slide = 0.0
        for _ in 0..<3 {
            let point = Point(
                x: candidate.natural.x + candidate.outward.x * slide,
                y: candidate.natural.y + candidate.outward.y * slide
            )
            let missing = curve(depthOf(point)) - outOf(point)
            slide = max(-give, slide + missing / rate)
        }
        return slide
    }

    /// The smooth curve `out = f(depth)` nearest the points that sits at or
    /// beyond every point's `floor`: a least-squares fit (quadratic from three
    /// points, a line from two), shifted out by the most any floor sticks out.
    private static func fitEnvelope(_ points: [(depth: Double, out: Double, floor: Double)]) -> (Double) -> Double {
        let degree = points.count >= 3 ? 2 : 1
        // Centred and scaled, so the normal equations stay well-conditioned.
        let mean = points.reduce(0) { $0 + $1.depth } / Double(points.count)
        let farthest = points.map { abs($0.depth - mean) }.max() ?? 0
        let spread = farthest == 0 ? 1 : farthest
        let t = { (depth: Double) in (depth - mean) / spread }
        let coefficients = leastSquares(points.map { t($0.depth) }, points.map(\.out), degree: degree)
        let base = { (depth: Double) -> Double in
            coefficients.enumerated().reduce(0) { sum, term in sum + term.element * pow(t(depth), Double(term.offset)) }
        }
        let shift = max(0, points.map { $0.floor - base($0.depth) }.max() ?? 0)
        return { base($0) + shift }
    }

    /// Polynomial least squares by the normal equations, degree 1 or 2.
    private static func leastSquares(_ xs: [Double], _ ys: [Double], degree: Int) -> [Double] {
        let size = degree + 1
        var matrix = Array(repeating: Array(repeating: 0.0, count: size + 1), count: size)
        for i in xs.indices {
            for row in 0..<size {
                for column in 0..<size {
                    matrix[row][column] += pow(xs[i], Double(row + column))
                }
                matrix[row][size] += ys[i] * pow(xs[i], Double(row))
            }
        }
        // Gaussian elimination with partial pivoting.
        for column in 0..<size {
            var pivot = column
            for row in (column + 1)..<size where abs(matrix[row][column]) > abs(matrix[pivot][column]) {
                pivot = row
            }
            matrix.swapAt(column, pivot)
            let lead = matrix[column][column]
            // Degenerate (every row at one depth): a flat line through the
            // mean, which the envelope shift then pushes out.
            if abs(lead) < 1e-9 {
                var flat = Array(repeating: 0.0, count: size)
                flat[0] = ys.reduce(0, +) / Double(ys.count)
                return flat
            }
            for row in 0..<size where row != column {
                let factor = matrix[row][column] / lead
                for k in column...size {
                    matrix[row][k] -= factor * matrix[column][k]
                }
            }
        }
        return matrix.enumerated().map { index, row in row[size] / row[index] }
    }
}
