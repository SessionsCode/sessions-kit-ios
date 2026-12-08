import Foundation

/// The best seats left for a party: what a box office picks when a buyer says
/// "four, wherever's good" — the web's `bestAvailable.ts`, ported as is.
///
/// "Good" is the house's own geometry: on the centre line, a few rows back from
/// the stage, and together. Every seat is scored by how far it sits from that
/// point (in seats sideways, rows deep), and a party is only seated in a *run*
/// of neighbours in one row: seats next to each other on the drawing, with no
/// taken seat, aisle, or wheelchair space between them. When no run is long
/// enough the party splits into the fewest, best runs that are.
///
/// Pure, so it can be tested against a real house. Ids are bare spot ids.
enum BestAvailable {
    /// How far back the ideal row sits, as a share of the house's depth: a
    /// third of the way back, where a proscenium's sightlines settle.
    static let idealDepth = 0.35
    /// A row off the ideal costs more than a seat off centre.
    static let depthWeight = 1.5
    /// An obstructed seat is worth several seats of walking away from.
    static let obstructedCost = 4.0
    /// A step-free seat goes to a party last, so it is still there for
    /// somebody who needs it — but a nearly full house still sells it.
    static let accessibleCost = 100.0
    /// Leaving one lone seat at the end of a run makes a seat nobody books.
    static let orphanCost = 1.0
    /// How much a seat's distance from the party outweighs how good it is,
    /// when nothing beside the party is free.
    static let nearnessWeight = 2.0
    /// Neighbours further apart than this many pitches have an aisle between them.
    static let aisleGap = 1.6

    private struct Placed {
        let seat: Seat
        /// Distance off the centre line, in map units, signed.
        let lateral: Double
        /// Distance from the stage, in map units: its row's, once in a run.
        var depth: Double
    }

    /// The ids of the best `count` seats, in seat order. Fewer than `count`
    /// when the house hasn't that many free; empty when it has none.
    /// Wheelchair and companion spaces are never handed out, whatever
    /// `isFree` says: they are for the people who need them.
    static func seats(
        _ spots: [Seat],
        count: Int,
        stage: SeatMapStage?,
        isFree: @escaping (Seat) -> Bool
    ) -> [String] {
        guard count > 0 else { return [] }
        let seats = spots.filter { $0.kind == "spot" }
        guard !seats.isEmpty else { return [] }

        let pitch = pitchOf(seats)
        let runs = runsOf(seats.map(frameOf(seats, stage)), pitch: pitch)
        let ideal = idealDepthOf(runs)

        var taken = Set<String>()
        let free: (Placed?) -> Bool = { seat in
            guard let seat else { return false }
            return !taken.contains(seat.seat.bareId) && isFree(seat.seat)
        }

        var chosen: [Placed] = []
        var left = count
        // The whole party together if anywhere can; otherwise the longest run
        // that still exists, then the rest the same way.
        var size = left
        while left > 0, size > 0 {
            guard let best = bestRun(runs, size: min(size, left), free: free, cost: { run, start, size in
                costOf(run, start: start, size: size, ideal: ideal, pitch: pitch, free: free)
            }) else {
                size -= 1
                continue
            }
            for seat in best { taken.insert(seat.seat.bareId) }
            chosen += best
            left -= best.count
            size = min(size, left)
        }

        return chosen
            .sorted { a, b in
                if a.seat.sectionId != b.seat.sectionId { return a.seat.sectionId < b.seat.sectionId }
                if a.seat.rowIndex != b.seat.rowIndex { return a.seat.rowIndex < b.seat.rowIndex }
                return a.lateral < b.lateral
            }
            .map(\.seat.bareId)
    }

    /// The one best seat to add to a party that already has `party`, without
    /// moving any of them: first a free seat that extends one of the party's
    /// runs along its row — the end nearer the centre when both are free — and
    /// failing that, the free seat nearest the party, weighed against how good
    /// a seat it is. Nil when nothing is free. With no party yet, the best
    /// seat anywhere.
    static func beside(
        _ spots: [Seat],
        party: [String],
        stage: SeatMapStage?,
        isFree: @escaping (Seat) -> Bool
    ) -> String? {
        let members = Set(party)
        let open: (Seat) -> Bool = { !members.contains($0.bareId) && isFree($0) }
        if members.isEmpty {
            return seats(spots, count: 1, stage: stage, isFree: open).first
        }
        let seats = spots.filter { $0.kind == "spot" }
        guard !seats.isEmpty else { return nil }

        let pitch = pitchOf(seats)
        let runs = runsOf(seats.map(frameOf(seats, stage)), pitch: pitch)
        let ideal = idealDepthOf(runs)
        let free: (Placed?) -> Bool = { seat in seat.map { open($0.seat) } ?? false }
        let cost: ([Placed], Int) -> Double = { run, index in
            costOf(run, start: index, size: 1, ideal: ideal, pitch: pitch, free: free)
        }

        // Beside a member of the party, in the same run.
        var best: (id: String, cost: Double)?
        for run in runs {
            for (index, seat) in run.enumerated() where free(seat) {
                let touches = members.contains(at(run, index - 1)?.seat.bareId ?? "")
                    || members.contains(at(run, index + 1)?.seat.bareId ?? "")
                guard touches else { continue }
                let total = cost(run, index)
                if best == nil || total < best!.cost - 1e-9 {
                    best = (seat.seat.bareId, total)
                }
            }
        }
        if let best { return best.id }

        // Nowhere along the party's rows: the nearest free seat, as a seat.
        // Members are any seat in the party, wheelchair spaces too.
        let placed = spots.filter { members.contains($0.bareId) }
        for run in runs {
            for (index, seat) in run.enumerated() where free(seat) {
                let nearest = placed.map { hypot($0.x - seat.seat.x, $0.y - seat.seat.y) }.min() ?? .infinity
                let total = nearnessWeight * nearest / pitch + cost(run, index)
                if best == nil || total < best!.cost - 1e-9 {
                    best = (seat.seat.bareId, total)
                }
            }
        }
        return best?.id
    }

    private static func at(_ run: [Placed], _ index: Int) -> Placed? {
        run.indices.contains(index) ? run[index] : nil
    }

    private static func idealDepthOf(_ runs: [[Placed]]) -> Double {
        let depths = runs.flatMap { $0.map(\.depth) }
        let front = depths.min() ?? 0
        let back = depths.max() ?? 0
        return front + (back - front) * idealDepth
    }

    /// The cheapest window of `size` free neighbours in any run.
    private static func bestRun(
        _ runs: [[Placed]],
        size: Int,
        free: (Placed?) -> Bool,
        cost: ([Placed], Int, Int) -> Double
    ) -> [Placed]? {
        var best: (seats: [Placed], cost: Double)?
        for run in runs {
            // Slide a window along the run, restarting past every seat it can't use.
            var streak = 0
            for index in run.indices {
                streak = free(run[index]) ? streak + 1 : 0
                if streak < size { continue }
                let start = index - size + 1
                let total = cost(run, start, size)
                if best == nil || total < best!.cost - 1e-9 {
                    best = (Array(run[start...index]), total)
                }
            }
        }
        return best?.seats
    }

    private static func costOf(
        _ run: [Placed],
        start: Int,
        size: Int,
        ideal: Double,
        pitch: Double,
        free: (Placed?) -> Bool
    ) -> Double {
        let window = run[start..<min(run.count, start + size)]
        let lateral = window.reduce(0) { $0 + $1.lateral } / Double(window.count)
        let depth = window.reduce(0) { $0 + $1.depth } / Double(window.count)
        var cost = abs(lateral) / pitch + depthWeight * abs(depth - ideal) / pitch
        for seat in window {
            if seat.seat.obstructedView { cost += obstructedCost }
            if seat.seat.accessible { cost += accessibleCost }
        }
        // A single free seat stranded between this party and the end of the
        // run, or a taken seat, on either side.
        let end = start + size
        if free(at(run, start - 1)), !free(at(run, start - 2)) { cost += orphanCost }
        if free(at(run, end)), !free(at(run, end + 1)) { cost += orphanCost }
        return cost
    }

    /// Where each seat sits relative to the stage: sideways off its centre
    /// line, and how far back. A house with no stage drawn faces the top of
    /// the map.
    private static func frameOf(_ seats: [Seat], _ stage: SeatMapStage?) -> (Seat) -> Placed {
        guard let stage else {
            let xs = seats.map(\.x)
            let centre = ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2
            let top = seats.map(\.y).min() ?? 0
            return { Placed(seat: $0, lateral: $0.x - centre, depth: $0.y - top) }
        }
        // `rotation` is clockwise, and at 0 the stage faces +y.
        let angle = stage.rotation * .pi / 180
        let facing = (x: -sin(angle), y: cos(angle))
        let across = (x: cos(angle), y: sin(angle))
        return { seat in
            let dx = seat.x - stage.x
            let dy = seat.y - stage.y
            let forward = dx * facing.x + dy * facing.y
            let sideways = dx * across.x + dy * across.y
            switch stage.form {
            // Audience all the way round: every side is the front, so only
            // the distance counts.
            case .inTheRound:
                return Placed(seat: seat, lateral: 0, depth: hypot(dx, dy))
            // Two banks facing each other: either side of the stage is as good.
            case .traverse:
                return Placed(seat: seat, lateral: sideways, depth: abs(forward))
            case .end:
                return Placed(seat: seat, lateral: sideways, depth: max(0, forward))
            }
        }
    }

    /// Each row as runs of neighbours in seat order, split wherever the gap
    /// to the next seat is an aisle. Rows keep the order they were drawn in,
    /// so ties break as they do on the web.
    private static func runsOf(_ placed: [Placed], pitch: Double) -> [[Placed]] {
        var order: [String] = []
        var rows: [String: [Placed]] = [:]
        for seat in placed {
            let key = "\(seat.seat.sectionId)\u{0}\(seat.seat.rowLabel)"
            if rows[key] == nil { order.append(key) }
            rows[key, default: []].append(seat)
        }
        var runs: [[Placed]] = []
        for key in order {
            let seats = rows[key] ?? []
            // A row is one distance from the stage, whatever its curve does:
            // rows wrapped round a stage bring their ends forward, and scoring
            // each seat's own depth would pull a party off the middle.
            let depths = seats.map(\.depth).sorted()
            let depth = depths[depths.count / 2]
            let row = seats
                .map { Placed(seat: $0.seat, lateral: $0.lateral, depth: depth) }
                .sorted { $0.lateral < $1.lateral }
            var run: [Placed] = []
            for seat in row {
                if let previous = run.last,
                   hypot(seat.seat.x - previous.seat.x, seat.seat.y - previous.seat.y) > pitch * aisleGap {
                    runs.append(run)
                    run = []
                }
                run.append(seat)
            }
            if !run.isEmpty { runs.append(run) }
        }
        return runs
    }

    /// The usual distance between neighbouring seats: the median nearest gap.
    private static func pitchOf(_ seats: [Seat]) -> Double {
        var order: [String] = []
        var rows: [String: [Seat]] = [:]
        for seat in seats {
            let key = "\(seat.sectionId)\u{0}\(seat.rowLabel)"
            if rows[key] == nil { order.append(key) }
            rows[key, default: []].append(seat)
        }
        var gaps: [Double] = []
        for key in order {
            let sorted = (rows[key] ?? []).sorted { $0.x != $1.x ? $0.x < $1.x : $0.y < $1.y }
            for (a, b) in zip(sorted, sorted.dropFirst()) {
                gaps.append(hypot(b.x - a.x, b.y - a.y))
            }
        }
        guard !gaps.isEmpty else { return 1 }
        gaps.sort()
        let median = gaps[gaps.count / 2]
        return median == 0 ? 1 : median
    }
}
