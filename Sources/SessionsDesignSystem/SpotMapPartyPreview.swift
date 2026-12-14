import CoreGraphics
import SwiftUI

/// A face on a booking picture: a party member on their spot, a person in the
/// party's capsule, the staff on a summary card, a business's mark.
public struct BookingFace: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: URL?
    public let thumbHash: String?

    public init(id: String, name: String, url: URL? = nil, thumbHash: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.thumbHash = thumbHash
    }
}

/// A small still picture of the room with only a party's spots in it — the
/// web's `SpotMapPartyPreview` inside the map-only `BookedHero`.
///
/// Drawn by the picker's own renderer (``SpotMapCanvas``), so every reformer,
/// bike and seat looks as it did when it was picked. The party's spots are lit
/// in the accent, each with the face of whoever is on it (its number when
/// nobody is named); every other spot sits in one quiet tone, because what is
/// free or taken no longer matters once you are booked. Framed around the
/// whole room and turned a quarter when that fills the strip better
/// (``SpotMapPartyLayout``), at one fixed height in a rounded card. The
/// party's faces and places ride a capsule over the corner away from their
/// own spots, so it never covers what it describes.
public struct SpotMapPartyPreview: View {
    /// The room as the session's map stores it, in map units, unframed: the
    /// spots (their `id`s in the same form as `party`'s), the stage at its
    /// authored place and angle, and the markings around them.
    public struct Room: Sendable, Hashable {
        public var spots: [SpotMapSpot]
        public var stage: SpotMapStageShape?
        public var markings: [SpotMapMarking]

        public init(spots: [SpotMapSpot], stage: SpotMapStageShape?, markings: [SpotMapMarking] = []) {
            self.spots = spots
            self.stage = stage
            self.markings = markings.filter(\.isDrawn)
        }
    }

    /// The card's height: the web's 9.5rem map-only hero, on the iPhone's
    /// 8pt grid.
    public static let height: CGFloat = 152
    /// Room between the card's edge and the room, as the web's 0.75rem.
    static let inset: CGFloat = 12

    let room: Room
    let party: Set<String>
    let occupants: [String: BookingFace]
    let people: [BookingFace]
    let places: String?
    let accessibilityLabel: String
    /// What the capsule holds in place of the faces and places, when the host
    /// draws its own (``capsule(_:)``).
    private var customCapsule: AnyView?
    /// A close-up of the party's corner rather than the whole room
    /// (``closeUp(opening:label:)``).
    private var closeUp = false
    /// Whether the room may turn a quarter to fill the box (``upright()``).
    private var turns = true
    /// What a tap on the card does: open the whole map.
    private var onOpen: (() -> Void)?
    private var openLabel: String?
    /// The card's height; ``height`` unless the host draws the room larger.
    private var cardHeight: CGFloat = Self.height
    /// The room fills the card, its long side cut around the party
    /// (``filling()``), rather than the whole of it fitting inside.
    private var fills = false
    /// No corners or hairline of its own: the host's surface is the card
    /// (``flush()``).
    private var flushes = false
    /// Stands in for the card while its room is read (``placeholder()``).
    private var isPlaceholder = false

    @Environment(\.brandTheme) private var brand
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var width: CGFloat = 0

    /// - Parameters:
    ///   - party: The ids of the spots the party holds — the only ones lit.
    ///   - occupants: Who is on which of them, by spot id; their face
    ///     replaces the spot's number.
    ///   - people: The party's faces for the capsule, the viewer first.
    ///   - places: "Spot 5", "Spots 3 and 4", "5 spots" (``partyPlaces(_:seats:)``).
    ///   - accessibilityLabel: Who sits where, for VoiceOver; the places
    ///     when empty.
    public init(
        room: Room,
        party: Set<String>,
        occupants: [String: BookingFace] = [:],
        people: [BookingFace] = [],
        places: String?,
        accessibilityLabel: String = ""
    ) {
        self.room = room
        self.party = party
        self.occupants = occupants
        self.people = people
        self.places = places
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        if isPlaceholder {
            card
                // Read as loading, not as a map to act on.
                .accessibilityHidden(true)
        } else {
            card
        }
    }

    @ViewBuilder private var card: some View {
        let layout = layout()
        let inset = layout?.zoomed == true || fills ? 0 : Self.inset
        let corner = flushes ? 0 : brand.radii.card
        // One quiet surface and a hairline, as the booked map card settled
        // on: the lit spots are the only accent on the card. A placeholder's
        // surface carries the skeleton's sweep under the room's spots.
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(brand.surfacePrimaryText.opacity(0.05))
            .modifier(PlaceholderSweep(active: isPlaceholder))
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(brand.surfacePrimaryText.opacity(flushes ? 0 : 0.1), lineWidth: 1)
            }
            .overlay(alignment: .topLeading) {
                if let layout {
                    picture(layout)
                        .padding(inset)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: capsuleAlignment(layout?.capsuleCorner ?? .bottomTrailing)) {
                if customCapsule != nil || places != nil || !people.isEmpty {
                    capsule.padding(10)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .onTapGesture { onOpen?() }
            .allowsHitTesting(onOpen != nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel.isEmpty ? (places ?? "") : accessibilityLabel)
            .accessibilityHint(openLabel ?? "")
            .accessibilityAddTraits(onOpen != nil ? .isButton : .isImage)
            .accessibilityAction { onOpen?() }
    }

    /// The close-up drawn edge to edge when there is one, else the whole room
    /// inside the card's inset.
    private func layout() -> SpotMapPartyLayout? {
        guard width > 0 else { return nil }
        if fills {
            return SpotMapPartyLayout(room: room, party: party, box: CGSize(width: width, height: cardHeight), turns: false, fill: true)
        }
        if closeUp {
            let full = SpotMapPartyLayout(room: room, party: party, box: CGSize(width: width, height: cardHeight), closeUp: true, turns: turns)
            if full.zoomed { return full }
        }
        let box = CGSize(width: max(width - Self.inset * 2, 0), height: cardHeight - Self.inset * 2)
        return SpotMapPartyLayout(room: room, party: party, box: box, turns: turns)
    }

    /// The same picture, never turned: the room as it was picked from, front
    /// at the top, centred in whatever box it gets. The whole map's sheet,
    /// where a box that changes shape between detents must not turn the room
    /// under the buyer's finger.
    public func upright() -> SpotMapPartyPreview {
        var copy = self
        copy.turns = false
        return copy
    }

    /// The same card as a close-up of the party's corner of the room, the
    /// whole of it one tap away: `onOpen` opens it, and `label` says so to
    /// VoiceOver ("Show the whole map"). The web's booked card.
    public func closeUp(opening onOpen: (() -> Void)?, label: String) -> SpotMapPartyPreview {
        var copy = self
        copy.closeUp = true
        copy.onOpen = onOpen
        copy.openLabel = onOpen == nil ? nil : label
        return copy
    }

    /// The same card standing in for itself while its room is read: the
    /// room's spots where they sit, in the card's quiet tone over the
    /// skeleton's sweep, with the party's own lit — no faces and no capsule,
    /// which come with the booking's people. Built from the room's outline,
    /// at the framing the room will take, so the room fades in over it with
    /// nothing moving.
    public func placeholder() -> SpotMapPartyPreview {
        var copy = self
        copy.isPlaceholder = true
        copy.onOpen = nil
        copy.openLabel = nil
        return copy
    }

    /// The same picture of the whole room at `height`: the whole map's sheet.
    public func drawnHeight(_ height: CGFloat) -> SpotMapPartyPreview {
        var copy = self
        copy.cardHeight = height
        return copy
    }

    /// The room filling the card edge to edge, upright: whole when it is
    /// the card's shape, its long side cut around the party when it isn't —
    /// a press-and-hold peek, where the room should be large, not banded.
    public func filling() -> SpotMapPartyPreview {
        var copy = self
        copy.fills = true
        copy.turns = false
        return copy
    }

    /// The same picture with no corners or hairline of its own, for a host
    /// whose own surface is the card (a peek).
    public func flush() -> SpotMapPartyPreview {
        var copy = self
        copy.flushes = true
        return copy
    }

    /// The upright room's height over its width, framed as the card frames
    /// it: what a host sizes its box by to draw it whole without bands.
    public static func aspect(of room: Room) -> CGFloat? {
        SpotMapPartyLayout.uprightWindow(room).map { CGFloat($0.height / max($0.width, 1)) }
    }

    private func picture(_ layout: SpotMapPartyLayout) -> some View {
        let scale = layout.scale
        return SpotMapCanvas(
            spots: layout.spots,
            stage: layout.stage,
            markings: layout.markings,
            framing: layout.window,
            accessibilityLabel: "",
            spotAccessibilityLabel: { $0.label },
            onTap: { _ in }
        )
        .allowsHitTesting(false)
        .frame(width: layout.box.width, height: layout.box.height, alignment: .top)
        // Cut only where the picture is cut from the room (a close-up, a
        // filled card): the whole room fits its box, and clipping it there
        // only cut a stage label longer than its stage ("INSTRUCTO").
        .clipShape(Rectangle().inset(by: layout.zoomed || fills ? 0 : -Self.inset))
        .overlay(alignment: .topLeading) {
            // Each member's face on their spot, in the picture's own units.
            ZStack(alignment: .topLeading) {
                ForEach(layout.spots.filter { occupants[$0.id] != nil }) { spot in
                    if let face = occupants[spot.id] {
                        // At the far end of a long spot, clear of its number,
                        // as large as its short side; on a seat, in the
                        // number's place — the web map's placement.
                        let placement = SpotMapDrawing.occupantPlacement(spot, scale: scale)
                        let side = max(14, placement.diameter)
                        Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: side)
                            .overlay(brand.radii.roundShape.stroke(brand.surfacePrimaryBackground, lineWidth: 1.5))
                            .position(
                                x: (spot.x - layout.window.minX) * scale + placement.offset.x,
                                y: (spot.y - layout.window.minY) * scale + placement.offset.y
                            )
                    }
                }
            }
            .frame(width: layout.box.width, height: layout.box.height, alignment: .topLeading)
        }
    }

    /// The same card with `content` in its capsule instead of the party's
    /// faces and places — still frosted, still on the corner away from them.
    public func capsule<Content: View>(@ViewBuilder _ content: () -> Content) -> SpotMapPartyPreview {
        var copy = self
        copy.customCapsule = AnyView(content())
        return copy
    }

    /// The party's faces (three, then "+N") and their places, frosted.
    @ViewBuilder private var capsule: some View {
        if let customCapsule {
            customCapsule
                .padding(6)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: brand.surfacePrimaryText.opacity(0.12), radius: 8, y: 4)
        } else {
            partyCapsule
        }
    }

    private var partyCapsule: some View {
        // A place that names nobody has no face to show: it counts in "+N" only.
        let shown = Array(people.filter { !$0.name.isEmpty || $0.url != nil }.prefix(3))
        return HStack(spacing: SessionsSpacing.sm) {
            if !shown.isEmpty {
                HStack(spacing: -8) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, face in
                        Avatar(name: face.name, url: face.url, thumbHash: face.thumbHash, size: 24)
                            .overlay(brand.radii.roundShape.stroke(brand.surfacePrimaryBackground, lineWidth: 1.5))
                            .zIndex(Double(shown.count - index))
                    }
                    if people.count > shown.count {
                        Text(verbatim: "+\(people.count - shown.count)")
                            .font(SessionsTypography.captionSmall.weight(.semibold))
                            .foregroundStyle(brand.surfacePrimaryText)
                            .padding(.leading, 12)
                    }
                }
            }
            if let places {
                Text(places)
                    .font(SessionsTypography.rowSubtitle.weight(.semibold).monospacedDigit())
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
            }
        }
        .padding(.leading, shown.isEmpty ? 10 : 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: brand.surfacePrimaryText.opacity(0.12), radius: 8, y: 4)
    }

    /// The physical corner as SwiftUI's alignment: the picture is never
    /// mirrored, so neither is the corner it leaves free.
    private func capsuleAlignment(_ corner: SpotMapFraming.Corner) -> Alignment {
        let rtl = layoutDirection == .rightToLeft
        switch corner {
        case .topLeading: return rtl ? .topTrailing : .topLeading
        case .topTrailing: return rtl ? .topLeading : .topTrailing
        case .bottomLeading: return rtl ? .bottomTrailing : .bottomLeading
        case .bottomTrailing: return rtl ? .bottomLeading : .bottomTrailing
        }
    }
}

/// "Spot 5", "Spots 3 and 4" — two or fewer by name, past that "5 spots" —
/// sorted as numbers; "Seat" for a show's seats. Nil when nothing is held.
/// The web's `bookedPlaces` and the staff page's places line.
public func partyPlaces(_ labels: [String], seats: Bool) -> String? {
    guard !labels.isEmpty else { return nil }
    let sorted = labels.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    if sorted.count > 2 {
        return L10n.format(seats ? "partyPreview.seatCount %lld" : "partyPreview.spotCount %lld", sorted.count)
    }
    let list = sorted.formatted(.list(type: .and).locale(L10n.locale))
    switch (seats, sorted.count) {
    case (true, 1): return L10n.format("partyPreview.seat.one %@", list)
    case (true, _): return L10n.format("partyPreview.seat.other %@", list)
    case (false, 1): return L10n.format("partyPreview.spot.one %@", list)
    default: return L10n.format("partyPreview.spot.other %@", list)
    }
}

/// How ``SpotMapPartyPreview`` lays a room into its box: the room turned a
/// quarter when that draws it markedly larger (the web's `decideTurn`), the
/// party's spots lit and the rest quiet, the window framed around the room
/// and widened to the box, and the corner the party's capsule takes.
public struct SpotMapPartyLayout: Sendable, Hashable {
    /// How much larger a turned room must draw before it is turned — the
    /// web's `TURN_ADVANTAGE`.
    public static let turnAdvantage = 1.15

    public let spots: [SpotMapSpot]
    public let stage: SpotMapStageShape?
    public let markings: [SpotMapMarking]
    /// The map units drawn, at the box's aspect.
    public let window: CGRect
    public let box: CGSize
    /// Turned a quarter counter-clockwise: the authored front on the left.
    public let turned: Bool
    /// The corner away from the party's spots: the capsule's.
    public let capsuleCorner: SpotMapFraming.Corner
    /// The window is a close-up of the party's corner of the room, not the
    /// whole room (``closeUp(room:party:pitch:box:)``).
    public let zoomed: Bool

    /// Points per map unit.
    public var scale: Double { window.width > 0 ? Double(box.width) / window.width : 0 }

    /// - Parameter closeUp: Frame the party and the spots right around them,
    ///   filling the box, rather than the whole room — the web's
    ///   `fit="party"`. The whole room stays when a close-up would draw it
    ///   barely bigger.
    /// - Parameter turns: Whether the room may turn a quarter when that fills
    ///   the box better; false keeps it as authored.
    /// - Parameter fill: Cover the box rather than fit in it: the window
    ///   takes the box's shape inside the room, centred on the party, so a
    ///   room wider than the box is cut at its sides, never banded.
    public init(room: SpotMapPartyPreview.Room, party: Set<String>, box: CGSize, closeUp: Bool = false, turns: Bool = true, fill: Bool = false) {
        self.box = box
        let upright = Self.frame(room, turned: false)
        let turnedFrame = Self.frame(room, turned: true)
        let turned: Bool = {
            guard turns, let upright, let turnedFrame, box.width > 0, box.height > 0 else { return false }
            let a = min(Double(box.width) / upright.window.width, Double(box.height) / upright.window.height)
            let b = min(Double(box.width) / turnedFrame.window.width, Double(box.height) / turnedFrame.window.height)
            return b > a * Self.turnAdvantage
        }()
        self.turned = turned
        let room = turned ? Self.turn(room) : room
        let framed = turned ? turnedFrame : upright
        var stage = framed?.stage
        stage?.icon = room.stage?.icon
        stage?.labelDisplay = room.stage?.labelDisplay ?? "text"
        self.stage = stage
        self.markings = room.markings
        self.spots = room.spots.map { spot in
            var spot = spot
            spot.state = party.contains(spot.id) ? .selected : .unavailable
            return spot
        }
        let whole = framed?.window ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let mine = room.spots.filter { party.contains($0.id) }
        let focus = Self.mean(mine.isEmpty ? room.spots : mine) ?? CGPoint(x: whole.midX, y: whole.midY)
        // The whole room in the box's shape, centred — or, asked for, a
        // close-up of the party's corner of it, which a tap on the card
        // trades for the whole room in a sheet (the web's `partyCloseUp`).
        let close: CGRect? = closeUp && box.width > 0 && box.height > 0
            ? Self.closeUp(
                room: whole,
                party: Self.bounds(of: mine),
                pitch: Self.pitch(of: mine, among: room.spots),
                box: box
            )
            : nil
        let window = if let close {
            close
        } else if fill, box.width > 0, box.height > 0 {
            Self.cover(whole, aspect: Double(box.height / box.width), focus: focus)
        } else if box.width > 0 {
            SpotMapFraming.crop(whole, aspect: Double(box.height / box.width), focus: focus)
        } else {
            whole
        }
        self.zoomed = close != nil
        self.window = window
        self.capsuleCorner = Self.capsuleCorner(window: window, party: Self.mean(mine))
    }

    /// The window of `whole` in the box's shape that the box is filled by:
    /// as much of the room as fits, centred on `focus`, inside the room.
    static func cover(_ whole: CGRect, aspect: Double, focus: CGPoint) -> CGRect {
        var width = whole.width
        var height = width * aspect
        if height > whole.height {
            height = whole.height
            width = height / aspect
        }
        func fit(_ center: Double, _ size: Double, _ start: Double, _ length: Double) -> Double {
            min(max(center - size / 2, start), start + length - size)
        }
        return CGRect(
            x: fit(focus.x, width, whole.minX, whole.width),
            y: fit(focus.y, height, whole.minY, whole.height),
            width: width,
            height: height
        )
    }

    /// The upright room's window, as the card frames it.
    static func uprightWindow(_ room: SpotMapPartyPreview.Room) -> CGRect? {
        frame(room, turned: false)?.window
    }

    /// The corner the capsule takes: across from the half the party sits in,
    /// both ways — the web's `data-party-x` / `data-party-y`. With no spots,
    /// the bottom trailing corner, as the web's default.
    public static func capsuleCorner(window: CGRect, party: CGPoint?) -> SpotMapFraming.Corner {
        guard let party else { return .bottomTrailing }
        let right = party.x - window.minX >= window.width / 2
        let bottom = party.y - window.minY >= window.height / 2
        switch (right, bottom) {
        case (true, true): return .topLeading
        case (true, false): return .bottomLeading
        case (false, true): return .topTrailing
        case (false, false): return .bottomTrailing
        }
    }

    /// Spot pitches of the room shown around the party on each side, and the
    /// fewest across and down: the web's `partyCloseUp` constants.
    static let aroundPitches = 0.5
    static let minAcrossPitches = 3.0
    static let minDownPitches = 3.0
    /// How much larger the spots must draw before the card zooms in.
    static let minGain = 1.15

    /// The close-up of `party` in `room`, in the box's proportions and kept
    /// inside the room where it is big enough; nil when it would draw the
    /// room barely bigger than the whole room does.
    public static func closeUp(room: CGRect, party: CGRect?, pitch: Double, box: CGSize) -> CGRect? {
        guard let party, pitch > 0, box.width > 0, box.height > 0, room.width > 0, room.height > 0 else { return nil }
        let around = pitch * aroundPitches
        var width = max(party.width + around * 2, pitch * minAcrossPitches)
        var height = max(party.height + around * 2, pitch * minDownPitches)
        let aspect = Double(box.width / box.height)
        if width / height < aspect { width = height * aspect } else { height = width / aspect }
        let roomScale = min(Double(box.width) / room.width, Double(box.height) / room.height)
        guard Double(box.width) / width >= roomScale * minGain else { return nil }
        func fit(_ center: Double, _ size: Double, _ start: Double, _ length: Double) -> Double {
            size >= length ? start + length / 2 - size / 2 : min(max(center - size / 2, start), start + length - size)
        }
        // Slid inside the room grown by the ring, so a party by the wall keeps
        // the ring on that side too: a party in the back row is never cut by
        // the card's edge.
        return CGRect(
            x: fit(party.midX, width, room.minX - around, room.width + around * 2),
            y: fit(party.midY, height, room.minY - around, room.height + around * 2),
            width: width,
            height: height
        )
    }

    /// The party's spots' bounds, each by its cell along the page.
    static func bounds(of spots: [SpotMapSpot]) -> CGRect? {
        guard !spots.isEmpty else { return nil }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for spot in spots {
            let quarter = abs(Int((spot.rotation / 90).rounded())) % 2 == 1
            let across = (quarter ? spot.cellDepth : spot.cellWidth) / 2
            let down = (quarter ? spot.cellWidth : spot.cellDepth) / 2
            minX = min(minX, spot.x - across)
            maxX = max(maxX, spot.x + across)
            minY = min(minY, spot.y - down)
            maxY = max(maxY, spot.y + down)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The distance from the party's spots to their nearest neighbour.
    static func pitch(of party: [SpotMapSpot], among spots: [SpotMapSpot]) -> Double {
        var best = Double.infinity
        for mine in party {
            for other in spots where other.id != mine.id {
                let distance = hypot(other.x - mine.x, other.y - mine.y)
                if distance > 0 { best = min(best, distance) }
            }
        }
        return best.isFinite ? best : 0
    }

    private static func mean(_ spots: [SpotMapSpot]) -> CGPoint? {
        guard !spots.isEmpty else { return nil }
        let count = Double(spots.count)
        return CGPoint(x: spots.map(\.x).reduce(0, +) / count, y: spots.map(\.y).reduce(0, +) / count)
    }

    private static func frame(_ room: SpotMapPartyPreview.Room, turned: Bool) -> (window: CGRect, stage: SpotMapStageShape?)? {
        let room = turned ? turn(room) : room
        return SpotMapFraming.frame(
            cells: room.spots.map {
                // The block's cell along the page: across a turned row it is
                // the row's depth.
                let quarter = abs(Int(($0.rotation / 90).rounded())) % 2 == 1
                return .init(x: $0.x, y: $0.y, width: quarter ? $0.cellDepth : $0.cellWidth, depth: quarter ? $0.cellWidth : $0.cellDepth)
            },
            stage: room.stage.map { .init(x: $0.x, y: $0.y, width: $0.width, depth: $0.depth, rotation: $0.rotation, label: $0.label) }
        )
    }

    /// The room a quarter counter-clockwise, as the web's `turnPoint`: the
    /// authored top on the left. Each spot turns with it; its number and any
    /// face stay upright, as the renderer draws them.
    static func turn(_ room: SpotMapPartyPreview.Room) -> SpotMapPartyPreview.Room {
        SpotMapPartyPreview.Room(
            spots: room.spots.map { spot in
                SpotMapSpot(
                    id: spot.id, label: spot.label, number: spot.number, x: spot.y, y: -spot.x,
                    rotation: spot.rotation - 90, icon: spot.icon, cellWidth: spot.cellWidth, cellDepth: spot.cellDepth,
                    wheelchair: spot.wheelchair, accessible: spot.accessible, state: spot.state
                )
            },
            stage: room.stage.map { stage in
                SpotMapStageShape(
                    x: stage.y, y: -stage.x, width: stage.width, depth: stage.depth, label: stage.label,
                    rotation: stage.rotation - 90, icon: stage.icon, labelDisplay: stage.labelDisplay
                )
            },
            markings: room.markings.map { marking in
                SpotMapMarking(
                    kind: marking.kind, label: marking.label, x: marking.y, y: -marking.x,
                    width: marking.width, height: marking.height, rotation: marking.rotation - 90
                )
            }
        )
    }
}

/// The skeleton's sweep, on a placeholder card's surface only.
private struct PlaceholderSweep: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.skeletonShimmer()
        } else {
            content
        }
    }
}
