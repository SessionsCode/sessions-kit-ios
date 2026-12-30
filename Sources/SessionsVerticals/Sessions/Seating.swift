import Foundation
import SessionsDesignSystem
import SessionsModels

// MARK: - Ticket types

/// One ticket type the buyer can pick a quantity of: a `Price` whose
/// `selection` is `chosen` and that is on sale — or, with `closed` set, one
/// the business keeps listed after it sold out or its sales ended.
public struct TicketType: Identifiable, Sendable, Hashable {
    /// Why a listed type can't be picked: the web's `closedChosenPriceStatus`.
    public enum Closed: String, Sendable, Hashable {
        case soldOut
        case ended
    }

    public let id: ID
    public let name: String
    public let description: String?
    /// `effectiveAmount ?? amount`: the tier price in force now, per ticket —
    /// one person's, on a group rate too.
    public let unitPrice: Int
    /// The most tickets one order may take: a multiple of `quantityStep`.
    public let maxPerOrder: Int?
    /// What's left of this type's own allocation, in tickets, or nil when it
    /// has none.
    public let available: Int?
    /// The per-ticket fee a seat still owes in money when a pass or
    /// membership pays for it: `feeAmount` on a price that charges its fee on
    /// pass seats, else `0` — the web's `ChosenPriceRow.feeOnEntitlement`.
    public var feeOnEntitlement: Int = 0
    /// How many the stepper moves by: `4` on a group rate sold in sets of
    /// four, `1` on an ordinary ticket. Every ticket is still one person's.
    public var quantityStep: Int = 1
    /// Set on a type kept on the picker though it can't be bought: it has no
    /// stepper and counts toward nothing.
    public var closed: Closed?
    /// The per-ticket fee already inside `unitPrice`, and what the business
    /// calls it: the summary splits it onto a line of its own.
    public var feeAmount: Int = 0
    public var feeName: String?

    /// A group rate: picked a whole set at a time.
    public var soldInSets: Bool { quantityStep > 1 }

    /// What one set costs: the stepper's step, at the per-ticket price.
    public var setPrice: Int { unitPrice * max(1, quantityStep) }

    /// `tickets` rounded down to whole sets of this type.
    func wholeSets(_ tickets: Int) -> Int {
        let step = max(1, quantityStep)
        let tickets = max(0, tickets)
        return tickets - tickets % step
    }
}

/// The ticket picker's quantities and limits, as the web's
/// `ChosenPriceSelection` computes them. Everything counts tickets, one per
/// person; a group rate's stepper moves a whole set at a time.
public struct TicketSelection: Sendable, Equatable {
    /// The types on sale, in the business's order: the ones a buyer can pick.
    public let types: [TicketType]
    /// Every row the picker lists: `types`, plus the closed types the
    /// business keeps showing, all in the business's order.
    public let rows: [TicketType]
    /// Places left in the session, or nil when it is uncapped.
    public let remainingCapacity: Int?
    /// The most tickets one order may take across every type together, or
    /// nil when the activity sets no order-wide limit.
    public let maxTicketsPerOrder: Int?
    public private(set) var quantities: [ID: Int] = [:]

    /// `types` may carry closed rows; they are listed but never picked.
    public init(types: [TicketType], remainingCapacity: Int?, maxTicketsPerOrder: Int? = nil) {
        self.rows = types
        self.types = types.filter { $0.closed == nil }
        self.remainingCapacity = remainingCapacity
        self.maxTicketsPerOrder = maxTicketsPerOrder
    }

    /// Whether the session sells ticket types at all. Without them one
    /// admission is bought at the session's price.
    public var sellsTicketTypes: Bool { !types.isEmpty }

    public func quantity(_ type: TicketType) -> Int { quantities[type.id] ?? 0 }

    /// The most tickets of `type` this order can hold: its per-order cap, its
    /// own allocation, and the session's remaining places and the order-wide
    /// ticket limit, each less the tickets the other types already take —
    /// every cap rounded down to whole sets of `type`.
    public func ceiling(_ type: TicketType) -> Int {
        ceiling(type, orderLimit: true)
    }

    private func ceiling(_ type: TicketType, orderLimit: Bool) -> Int {
        guard type.closed == nil else { return 0 }
        var limit = Int.max
        if let cap = type.maxPerOrder { limit = min(limit, type.wholeSets(cap)) }
        if let available = type.available { limit = min(limit, type.wholeSets(available)) }
        let others = admissions(excluding: type.id)
        if let remainingCapacity {
            limit = min(limit, type.wholeSets(remainingCapacity - others))
        }
        if orderLimit, let maxTicketsPerOrder {
            limit = min(limit, type.wholeSets(maxTicketsPerOrder - others))
        }
        return max(0, limit)
    }

    /// Tickets the order's other types take.
    private func admissions(excluding id: ID) -> Int {
        types.reduce(0) { $1.id == id ? $0 : $0 + quantity($1) }
    }

    public enum Note: Sendable, Equatable {
        case soldOut
        /// A listed type whose sales are over.
        case ended
        case left(Int)
        case max(Int)
    }

    /// The row's note: sold out (or, on a closed row, sales ended), a low
    /// allocation, or the per-order cap. Sold out is judged without the
    /// order-wide limit: a type the buyer can't add to because the rest of
    /// the order used the limit up still has seats, and calling it sold out
    /// would send them away. "N left" counts tickets.
    public func note(_ type: TicketType) -> Note? {
        switch type.closed {
        case .soldOut: return .soldOut
        case .ended: return .ended
        case nil: break
        }
        if ceiling(type, orderLimit: false) == 0 && quantity(type) == 0 { return .soldOut }
        if let available = type.available, RemainingCount.isShown(available) { return .left(available) }
        if let cap = type.maxPerOrder { return .max(cap) }
        return nil
    }

    /// Sets how many tickets of `type` are picked, clamped to what is left
    /// and rounded down to whole sets on a group rate.
    public mutating func setQuantity(_ quantity: Int, for type: TicketType) {
        let clamped = type.wholeSets(min(max(0, quantity), ceiling(type)))
        quantities[type.id] = clamped == 0 ? nil : clamped
    }

    /// One more set — one more ticket, on a type not sold in sets.
    public mutating func increment(_ type: TicketType) {
        setQuantity(quantity(type) + max(1, type.quantityStep), for: type)
    }

    /// One fewer set — one fewer ticket, on a type not sold in sets.
    public mutating func decrement(_ type: TicketType) {
        setQuantity(quantity(type) - max(1, type.quantityStep), for: type)
    }

    /// The most admissions this order could take: every type's own limits
    /// together, in tickets, within the session's places and the order-wide
    /// limit.
    public var largestParty: Int {
        guard sellsTicketTypes else { return 1 }
        var total = 0
        for type in types {
            let perOrder = type.maxPerOrder.map { type.wholeSets($0) } ?? .max
            let available = type.available.map { type.wholeSets($0) } ?? .max
            let cap = min(perOrder, available)
            total = cap > Int.max - total ? .max : total + cap
        }
        if let remainingCapacity { total = min(total, remainingCapacity) }
        if let maxTicketsPerOrder { total = min(total, maxTicketsPerOrder) }
        return max(0, total)
    }

    /// Grows the party to `count` admissions when it is smaller, adding to
    /// the types already picked first — a seat brings its ticket with it. A
    /// group rate grows only by whole sets that fit.
    public mutating func raiseParty(to count: Int) {
        guard sellsTicketTypes else { return }
        let ordered = types.filter { quantity($0) > 0 } + types.filter { quantity($0) == 0 }
        for type in ordered where partySize < count {
            let more = type.wholeSets(count - partySize)
            guard more > 0 else { continue }
            setQuantity(quantity(type) + more, for: type)
        }
    }

    /// Fits the party to a pick of `seats`: grown to a ticket for each seat,
    /// with the tickets it added recorded per type in `added`, and shrunk
    /// again from those when the pick gets smaller. Tickets the buyer chose
    /// themselves are never taken back.
    public mutating func fitParty(toSeats seats: Int, added: inout [ID: Int]) {
        guard sellsTicketTypes else { return }
        if partySize < seats {
            let before = quantities
            raiseParty(to: seats)
            for (id, quantity) in quantities where quantity > before[id] ?? 0 {
                added[id, default: 0] += quantity - (before[id] ?? 0)
            }
            return
        }
        for type in types where partySize > seats {
            guard let extra = added[type.id], extra > 0 else { continue }
            let drop = min(extra, type.wholeSets(partySize - seats), quantity(type))
            guard drop > 0 else { continue }
            setQuantity(quantity(type) - drop, for: type)
            added[type.id] = extra > drop ? extra - drop : nil
        }
    }

    /// Fits the party to exactly `seats` admissions, as a seat-driven pick
    /// does: grown as `fitParty` grows it, and shrunk from the tickets the
    /// pick added first, then from the last type — a seat let go takes its
    /// ticket with it, whoever chose it.
    public mutating func matchParty(toSeats seats: Int, added: inout [ID: Int]) {
        guard sellsTicketTypes else { return }
        fitParty(toSeats: seats, added: &added)
        for type in types.reversed() where partySize > seats {
            let over = partySize - seats
            // Whole sets, rounded up: a seat let go takes its set with it.
            let step = max(1, type.quantityStep)
            let drop = (over + step - 1) / step * step
            setQuantity(quantity(type) - min(quantity(type), drop), for: type)
            if let extra = added[type.id], extra > quantity(type) {
                added[type.id] = quantity(type) > 0 ? quantity(type) : nil
            }
        }
    }

    /// Admissions in the order: one per ticket.
    public var partySize: Int {
        sellsTicketTypes ? types.reduce(0) { $0 + quantity($1) } : 1
    }

    /// The tickets' list total, before codes, tax and tip.
    public func subtotal(sessionPrice: Int) -> Int {
        guard sellsTicketTypes else { return sessionPrice }
        return types.reduce(0) { $0 + $1.unitPrice * quantity($1) }
    }

    /// One line per distinct fee on what is picked — by amount and name, so an
    /// Adult and a Child carrying the same venue fee read as one charge.
    public var feeLines: [(name: String?, amount: Int, count: Int)] {
        var lines: [(name: String?, amount: Int, count: Int)] = []
        for type in types where type.feeAmount > 0 && quantity(type) > 0 {
            if let index = lines.firstIndex(where: { $0.amount == type.feeAmount && $0.name == type.feeName }) {
                lines[index].count += quantity(type)
            } else {
                lines.append((type.feeName, type.feeAmount, quantity(type)))
            }
        }
        return lines
    }

    /// Per-ticket fees a pass or membership leaves to money on this order:
    /// each picked type's `feeOnEntitlement` times its quantity.
    public var feeOnEntitlement: Int {
        types.reduce(0) { $0 + $1.feeOnEntitlement * quantity($1) }
    }

    var priceInputs: [PriceQuantityInput]? {
        guard sellsTicketTypes else { return nil }
        let picked = types.compactMap { type in
            quantity(type) > 0 ? PriceQuantityInput(price: type.id, quantity: quantity(type)) : nil
        }
        return picked.isEmpty ? nil : picked
    }
}

// MARK: - Seats

/// Spot ids come in two spellings: `gid://Sessions/Spot/<raw>` on `Spot.id`
/// and in `EntityRef` inputs, and the bare row id in `viewerHeldSpotIds`,
/// `viewerSpotIds` and the `unavailable` runs. Compare them bare.
enum SpotIds {
    static func bare(_ id: String) -> String {
        guard id.hasPrefix("gid://"), let slash = id.lastIndex(of: "/") else { return id }
        return String(id[id.index(after: slash)...])
    }

    /// A seat expanded from a block is `<blockId>-<rowIndex>-<spotIndex>`.
    static func blockPosition(_ id: String) -> (blockId: String, rowIndex: Int, spotIndex: Int)? {
        let bare = bare(id)
        guard let last = bare.lastIndex(of: "-") else { return nil }
        let head = bare[..<last]
        guard let previous = head.lastIndex(of: "-"),
              let spotIndex = Int(bare[bare.index(after: last)...]),
              let rowIndex = Int(head[head.index(after: previous)...]),
              previous > bare.startIndex
        else { return nil }
        return (String(head[..<previous]), rowIndex, spotIndex)
    }

    /// Expands `unavailable` rows (flat `[from, length, …]` pairs of spot
    /// indices) into bare spot ids.
    static func unavailable(_ rows: [SpotRowRuns]) -> Set<String> {
        var ids = Set<String>()
        for row in rows {
            let blockId = bare(row.blockId)
            var pair = 0
            while pair + 1 < row.runs.count {
                let from = row.runs[pair], length = row.runs[pair + 1]
                for index in from..<(from + max(0, length)) {
                    ids.insert("\(blockId)-\(row.rowIndex)-\(index)")
                }
                pair += 2
            }
        }
        return ids
    }
}

/// One seat as the picker draws it.
public struct Seat: Identifiable, Sendable, Hashable {
    public enum State: Sendable, Hashable {
        case available
        case selected
        /// Already bought by the viewer.
        case owned
        /// Sold, or held by someone else.
        case unavailable
        /// Not for sale: withheld by the house, or a companion seat this
        /// buyer can't take with its wheelchair space. Drawn apart from a
        /// taken seat, as the web map does — nobody bought it.
        case withheld
    }

    public let id: ID
    public let label: String
    public let rowLabel: String
    /// Where it is drawn: where it stands, unless crowded against the seat
    /// beside it (`SpotMapRowSpacing`).
    public internal(set) var x: Double
    public internal(set) var y: Double
    /// Degrees, as the web map turns a seat with its row.
    public var rotation: Double = 0
    /// Its block's drawing ("seat", "bike", …); nil draws a disc.
    public var icon: String?
    /// The room its block gives each seat: spot spacing across, row spacing
    /// deep. Nil when the block isn't known, and the picker sizes it from
    /// the seats' own spacing.
    public var cell: (width: Double, depth: Double)? { cellWidth.flatMap { w in cellDepth.map { (w, $0) } } }
    var cellWidth: Double?
    var cellDepth: Double?
    public let accessible: Bool
    public let obstructedView: Bool
    public let wheelchair: Bool
    /// For a companion seat the session sells only with its wheelchair space:
    /// the bare ids of those spaces.
    public let pairedSpaceIds: [String]
    /// Bought by the viewer.
    let owned: Bool
    /// None of sold, held by someone else, or withheld — before the pairing
    /// rule is applied (the viewer's own hold counts as free). Read `state`
    /// for what the buyer can tap.
    let free: Bool
    /// Withheld by the house (the spot has a hold reason): a house seat or a
    /// kill, never on sale.
    var withheld = false
    /// The free wheelchair space a tap picks along with this companion seat
    /// (bare id and label), while it would.
    public internal(set) var pairedSpaceId: String?
    public internal(set) var pairedSpaceLabel: String?
    /// The section the seat is in, for the selection readout.
    public let sectionName: String?
    public var state: State
    /// The bare id of the section the seat is in: a row is a section's row.
    public internal(set) var sectionId = ""
    public internal(set) var rowIndex = 0
    /// The seat's number without its row — "5" for B5 — as the map draws it.
    public internal(set) var spotLabel = ""
    /// `spot`, `wheelchair` or `companion`: only a plain seat is handed out
    /// by the best-available search.
    var kind = "spot"

    var bareId: String { SpotIds.bare(id.rawValue) }
    /// What the map draws on the seat: its number, or the label without its
    /// row letters when the map sent none.
    var number: String {
        if !spotLabel.isEmpty { return spotLabel }
        return label.hasPrefix(rowLabel) ? String(label.dropFirst(rowLabel.count)) : label
    }
    var isPairedCompanion: Bool { !pairedSpaceIds.isEmpty }
}

/// A block of the map as the picker draws its seats: their drawing and the
/// room each one gets.
struct SeatBlock: Sendable, Hashable {
    let icon: String?
    let spotSpacing: Double
    let rowSpacing: Double
}

/// A section's seats with their state for this showtime, in the web's
/// `SpotMapModel` order: selected, owned, withheld, unavailable, available.
struct SeatLayout: Sendable, Equatable {
    var seats: [Seat]

    /// `selected` is the pick, in the order it was held; nil reads it from
    /// `viewerHeld`. `maxSeats` is how many seats the order can take — 1 when
    /// the session sells one admission, so a pick is always one seat.
    init(
        spots: [SpotData],
        unavailable: [SpotRowRuns],
        viewerHeld: [ID],
        viewerOwned: [ID],
        selected: [String]?,
        pairedCompanions: [PairedCompanionSpotData] = [],
        maxSeats: Int = 1,
        sectionName: String? = nil,
        sectionId: ID? = nil,
        blocks: [String: SeatBlock] = [:]
    ) {
        let blocked = SpotIds.unavailable(unavailable)
        let held = viewerHeld.map { SpotIds.bare($0.rawValue) }
        let heldSet = Set(held)
        let owned = Set(viewerOwned.map { SpotIds.bare($0.rawValue) })
        let pairs = Dictionary(
            pairedCompanions.map { (SpotIds.bare($0.spotId.rawValue), $0.wheelchairSpotIds.map { SpotIds.bare($0.rawValue) }) },
            uniquingKeysWith: { a, _ in a }
        )
        let base = spots.map { spot in
            let bare = SpotIds.bare(spot.id.rawValue)
            let block = SpotIds.blockPosition(bare).flatMap { blocks[$0.blockId] }
            var seat = Seat(
                id: spot.id,
                label: spot.label,
                rowLabel: spot.rowLabel,
                x: spot.x,
                y: spot.y,
                accessible: spot.accessible,
                obstructedView: spot.obstructedView,
                wheelchair: spot.kind == "wheelchair",
                pairedSpaceIds: pairs[bare] ?? [],
                owned: owned.contains(bare),
                // A viewer's own live hold is in the runs too; it's their
                // pick, never a seat taken from them.
                free: heldSet.contains(bare) || (spot.holdReason == nil && !blocked.contains(bare)),
                withheld: spot.holdReason != nil,
                sectionName: sectionName,
                state: .available,
                sectionId: sectionId.map { SpotIds.bare($0.rawValue) } ?? "",
                rowIndex: spot.rowIndex,
                spotLabel: spot.spotLabel,
                kind: spot.kind
            )
            seat.rotation = spot.rotation
            seat.icon = block?.icon
            seat.cellWidth = block?.spotSpacing
            seat.cellDepth = block?.rowSpacing
            return seat
        }
        // Seats crowded closer than a seat's width drawn clear of each other
        // (`SpotMapRowSpacing`), each at its own size.
        let placed = SpotMapRowSpacing.positions(base.map {
            .init(x: $0.x, y: $0.y, rotation: $0.rotation, width: $0.cellWidth ?? 0, depth: $0.cellDepth ?? 0)
        })
        let fitted = zip(base, placed).map { seat, point in
            var seat = seat
            seat.x = point.x
            seat.y = point.y
            return seat
        }
        seats = Self.resolving(fitted, held: selected ?? held, maxSeats: maxSeats)
    }

    /// Each seat's state for the pick `held` — the web `SpotMapModel`'s
    /// `#stateFor`. A paired companion seat is the buyer's only beside one of
    /// its wheelchair spaces: one they own, one in the pick (while the order
    /// has room for one more seat), or a free one a tap picks with it (while
    /// it has room for two). Otherwise it's not for sale to them — drawn like
    /// a withheld seat, never as one a tap would hold and the checkout then
    /// refuse.
    static func resolving(_ seats: [Seat], held: [String], maxSeats: Int) -> [Seat] {
        let picked = Set(held)
        let owned = Set(seats.filter(\.owned).map(\.bareId))
        let byId = Dictionary(seats.map { ($0.bareId, $0) }, uniquingKeysWith: { a, _ in a })
        return seats.map { seat in
            var seat = seat
            seat.pairedSpaceId = nil
            seat.pairedSpaceLabel = nil
            if picked.contains(seat.bareId) {
                seat.state = .selected
            } else if seat.owned {
                seat.state = .owned
            } else if !seat.free {
                // Withheld before taken, as the web's `#stateFor` orders them.
                seat.state = seat.withheld ? .withheld : .unavailable
            } else if !seat.isPairedCompanion || seat.pairedSpaceIds.contains(where: owned.contains) {
                seat.state = .available
            } else if seat.pairedSpaceIds.contains(where: picked.contains) {
                seat.state = picked.count + 1 <= maxSeats ? .available : .withheld
            } else if maxSeats >= 2,
                      let space = seat.pairedSpaceIds.lazy.compactMap({ byId[$0] }).first(where: { $0.free && !$0.owned }) {
                seat.state = .available
                seat.pairedSpaceId = space.bareId
                seat.pairedSpaceLabel = space.label
            } else {
                seat.state = .withheld
            }
            return seat
        }
    }

    /// What a tap on a seat does to the pick.
    enum Tap: Equatable {
        /// Let these seats go; the rest of the pick stays.
        case release([String])
        /// Hold these seats, then let `releasing` go. A seat the buyer already
        /// holds is held again with them, so the pair's holds lapse together.
        case hold([String], releasing: [String])
    }

    /// A tap on the pick lets it go, with any companion seat that was only
    /// the buyer's beside it. A tap on a companion picks its free space with
    /// it, or joins the space already picked. Any other seat replaces the
    /// pick — tapping a different seat obviously means "that one instead".
    static func tap(_ seat: Seat, in seats: [Seat], held: [String]) -> Tap? {
        if held.contains(seat.bareId) {
            let rest = held.filter { $0 != seat.bareId }
            let owned = Set(seats.filter(\.owned).map(\.bareId))
            let byId = Dictionary(seats.map { ($0.bareId, $0) }, uniquingKeysWith: { a, _ in a })
            let kept = rest.filter { id in
                guard let companion = byId[id], companion.isPairedCompanion else { return true }
                return companion.pairedSpaceIds.contains { rest.contains($0) || owned.contains($0) }
            }
            return .release(held.filter { !kept.contains($0) })
        }
        guard seat.state == .available else { return nil }
        if let space = seat.pairedSpaceId {
            return .hold([space, seat.bareId], releasing: held)
        }
        if seat.isPairedCompanion, seat.pairedSpaceIds.contains(where: held.contains) {
            return .hold(held + [seat.bareId], releasing: [])
        }
        return .hold([seat.bareId], releasing: held)
    }

    /// The pick cut to `count` seats when the party shrinks: every seat that
    /// isn't a paired companion first — the wheelchair space is why the pair
    /// was picked — then companion seats still beside a space it keeps. Never below one seat: a held seat
    /// with no tickets yet is the buyer's to keep while they choose.
    static func trimmed(_ held: [String], in seats: [Seat], to count: Int) -> [String] {
        let limit = max(1, count)
        guard held.count > limit else { return held }
        let byId = Dictionary(seats.map { ($0.bareId, $0) }, uniquingKeysWith: { a, _ in a })
        let owned = Set(seats.filter(\.owned).map(\.bareId))
        var kept: [String] = []
        for id in held where byId[id]?.isPairedCompanion != true && kept.count < limit {
            kept.append(id)
        }
        for id in held where kept.count < limit {
            guard let seat = byId[id], seat.isPairedCompanion else { continue }
            if seat.pairedSpaceIds.contains(where: { kept.contains($0) || owned.contains($0) }) {
                kept.append(id)
            }
        }
        return held.filter(kept.contains)
    }

    /// The drawn extent, padded by a seat's radius.
    var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        guard let first = seats.first else { return nil }
        var box = (minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
        for seat in seats {
            box.minX = min(box.minX, seat.x); box.maxX = max(box.maxX, seat.x)
            box.minY = min(box.minY, seat.y); box.maxY = max(box.maxY, seat.y)
        }
        return box
    }

    /// A little over a third of the closest distance between two seats in a
    /// row, so neighbours keep a visible gap however tightly they're packed.
    var seatRadius: Double {
        var closest = Double.infinity
        // A row is its block's: every block of a studio's map can call its row
        // "1", and two bikes in different blocks can sit a sliver apart without
        // being neighbours.
        let rows = Dictionary(grouping: seats, by: { seat in
            "\(SpotIds.blockPosition(SpotIds.bare(seat.id.rawValue))?.blockId ?? "")/\(seat.rowLabel)"
        })
        for row in rows.values {
            let xs = row.map(\.x).sorted()
            for (a, b) in zip(xs, xs.dropFirst()) where b - a > 0 {
                closest = min(closest, b - a)
            }
        }
        return closest.isFinite ? closest * 0.36 : 0.5
    }
}

// MARK: - Production facts

/// The performance metafields a production card shows, read from
/// `metadata { name values }` the way `performanceMetadata.ts` does.
struct PerformanceFacts: Sendable, Equatable {
    var runtimeMinutes: Int?
    var contentRating: String?
    var presentationFormat: String?
    var accessibility: [String] = []

    static let formats: Set<String> = ["live", "digital", "film-35mm", "film-70mm", "3d", "imax"]
    static let accessibilityOptions = ["asl-interpreted", "audio-described", "captioned", "relaxed"]

    init(_ entries: [MetadataEntryData]) {
        var map: [String: [String]] = [:]
        for entry in entries where !entry.values.isEmpty { map[entry.name] = entry.values }
        func scalar(_ key: String) -> String? { map[key]?.first?.nilIfBlank }
        if let raw = scalar("sessions.runtime"), let value = Double(raw), value.isFinite {
            runtimeMinutes = max(0, Int(value.rounded()))
        }
        contentRating = scalar("sessions.content.rating")
        if let format = scalar("sessions.presentation.format"), Self.formats.contains(format) {
            presentationFormat = format
        }
        accessibility = (map["sessions.accessibility"] ?? []).filter(Self.accessibilityOptions.contains)
    }

    /// "1h 32m", as `formatRuntime` writes it.
    static func runtime(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    /// Compact accessibility labels, as the web's showtime chips abbreviate them.
    static func abbreviation(_ option: String) -> String {
        switch option {
        case "asl-interpreted": "ASL"
        case "audio-described": "AD"
        case "captioned": "CC"
        default: L10n.string("showtimes.accessibility.relaxed")
        }
    }
}
