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
            // Seats crowded closer than a seat's width drawn clear of each other.
            self.spots = SpotMapSpot.separated(spots)
            self.stage = stage
            self.markings = markings.filter(\.isDrawn)
        }
    }

    /// The card's height: 168, as the web's map-only hero and Android's card
    /// draw it. Fixed at every width: a wider card (an iPad's) shows more of
    /// the room around the party rather than growing taller, its close-up
    /// taking the box's shape with a spot pitch capped at
    /// ``SpotMapPartyLayout/maxPitchSize``.
    public static let height: CGFloat = 168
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
    ///   - people: The party's faces for the capsule; it orders them as
    ///     their seats read across the picture, anyone unseated after.
    ///   - places: "Spot 5", "Spots 3 and 4", "5 spots" (``partyPlaces(_:seats:)``):
    ///     what VoiceOver reads, and the capsule's text past three places
    ///     (``SpotMapPartyLayout/compactPlaces(fallback:)``).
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
        // The map's own ground (`SpotMapGround`), as the web's and Android's
        // booked card and the picker draw it: the surface with a thin wash
        // of the accent and an accent-traced hairline, so the small map is
        // the room the buyer picked from, not a grey copy of it. A
        // placeholder's ground carries the skeleton's sweep under the room's
        // spots.
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .spotMapGround(brand)
            .modifier(PlaceholderSweep(active: isPlaceholder))
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(SpotMapGround.hairline(brand), lineWidth: flushes ? 0 : 1)
            }
            .overlay(alignment: .topLeading) {
                if let layout {
                    picture(layout)
                        .padding(inset)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: capsuleAlignment(layout?.capsuleCorner ?? .topTrailing)) {
                if customCapsule != nil || places != nil || !people.isEmpty {
                    capsule(layout).padding(10)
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
        // A close-up never turns: the party's corner reads the same way on
        // every client, the front at the top, whatever the card's shape.
        if closeUp {
            let full = SpotMapPartyLayout(room: room, party: party, box: CGSize(width: width, height: cardHeight), closeUp: true, turns: false)
            if full.zoomed { return full }
        }
        let box = CGSize(width: max(width - Self.inset * 2, 0), height: cardHeight - Self.inset * 2)
        return SpotMapPartyLayout(room: room, party: party, box: box, turns: turns && !closeUp)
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
        // A close-up's room trails off toward the edges it cuts through, the
        // party's seats always at full strength (the web's `CloseUpFadeMask`).
        .mask {
            if let fade = layout.fade {
                CloseUpFadeMask(fade: fade, window: layout.window)
            } else {
                Rectangle()
            }
        }
        // Cut only where the picture is cut from the room (a close-up, a
        // filled card): the whole room fits its box, and clipping it there
        // only cut a stage label longer than its stage ("INSTRUCTO").
        .clipShape(Rectangle().inset(by: layout.zoomed || fills ? 0 : -Self.inset))
        .overlay(alignment: .topLeading) {
            // The party's row's letters, over the fade and upright in a
            // turned room: a touch firmer than the picker's, the one word of
            // where in the house they are (the web's `.RowEndLabel_party`).
            if !layout.rowLabels.isEmpty {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(layout.rowLabels.enumerated()), id: \.offset) { _, label in
                        Text(verbatim: label.label)
                            .font(.system(size: max(1, SpotMapRowLabels.size * scale), weight: .bold))
                            .tracking(SpotMapRowLabels.size * scale * 0.02)
                            .foregroundStyle(SpotMapDrawing.ink(brand).opacity(0.62))
                            .fixedSize()
                            .position(
                                x: (label.x - layout.window.minX) * scale,
                                y: (label.y - layout.window.minY) * scale
                            )
                    }
                }
                .frame(width: layout.box.width, height: layout.box.height, alignment: .topLeading)
                .accessibilityHidden(true)
            }
        }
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
    @ViewBuilder private func capsule(_ layout: SpotMapPartyLayout?) -> some View {
        if let customCapsule {
            customCapsule
                .padding(6)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: brand.surfacePrimaryText.opacity(0.12), radius: 8, y: 4)
        } else {
            partyCapsule(layout)
        }
    }

    /// The capsule's face size, in points: a small tag over the picture.
    static let capsuleFace: CGFloat = 20

    /// The party's faces in the order their seats read across the picture,
    /// left to right, and their places in that order with no "Spots" word —
    /// "F14 + F15" — a small tag. VoiceOver still reads the whole sentence
    /// (`places`). Before the picture is laid out, as given.
    private func partyCapsule(_ layout: SpotMapPartyLayout?) -> some View {
        let ordered = layout?.facesInMapOrder(people, occupants: occupants) ?? people
        let text = places.map { layout?.compactPlaces(fallback: $0) ?? $0 }
        // A place that names nobody has no face to show: it counts in "+N" only.
        let shown = Array(ordered.filter { !$0.name.isEmpty || $0.url != nil }.prefix(3))
        let face = Self.capsuleFace
        return HStack(spacing: 6) {
            if !shown.isEmpty {
                // Each face over a third of the one before, the leftmost on top.
                HStack(spacing: -(face / 3).rounded()) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, person in
                        Avatar(name: person.name, url: person.url, thumbHash: person.thumbHash, size: face)
                            .overlay(brand.radii.roundShape.stroke(brand.surfacePrimaryBackground, lineWidth: 1.5))
                            .zIndex(Double(shown.count - index))
                    }
                    if ordered.count > shown.count {
                        Text(verbatim: "+\(ordered.count - shown.count)")
                            .font(SessionsTypography.captionSmall.weight(.semibold))
                            .foregroundStyle(brand.surfacePrimaryText)
                            .padding(.leading, 10)
                    }
                }
            }
            if let text {
                Text(verbatim: text)
                    .font(SessionsTypography.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(brand.surfacePrimaryText)
                    .lineLimit(1)
            }
        }
        .padding(.leading, shown.isEmpty ? 8 : 3)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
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
    let list = sorted.listedNames(locale: L10n.locale)
    switch (seats, sorted.count) {
    case (true, 1): return L10n.format("partyPreview.seat.one %@", list)
    case (true, _): return L10n.format("partyPreview.seat.other %@", list)
    case (false, 1): return L10n.format("partyPreview.spot.one %@", list)
    default: return L10n.format("partyPreview.spot.other %@", list)
    }
}

/// How far in from each edge a close-up fades the room out, in map units —
/// the web's `CloseUpFade`. Zero on an edge that is the room's own.
public struct SpotMapCloseUpFade: Sendable, Hashable {
    public let left: Double
    public let right: Double
    public let top: Double
    public let bottom: Double

    public init(left: Double, right: Double, top: Double, bottom: Double) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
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
    /// How far in from each edge a close-up fades the room out
    /// (``closeUpFade(view:room:pitch:party:)``); nil when nothing fades.
    public let fade: SpotMapCloseUpFade?
    /// The party's own rows' letters a close-up draws over its fade
    /// (``closeUpRowLabels(_:view:fade:party:pitch:halfSize:)``), in map units.
    public let rowLabels: [SpotMapRowLabel]

    /// Points per map unit.
    public var scale: Double { window.width > 0 ? Double(box.width) / window.width : 0 }

    /// The party's spots as they read across the picture: left to right by
    /// where they are drawn (after any turn), the higher first where two
    /// line up — a theatre's numbers often run right to left, so this is
    /// not seat order.
    public var partyInMapOrder: [SpotMapSpot] {
        Self.mapOrder(spots.filter { $0.state == .selected })
    }

    /// `spots` left to right by drawn x, then top to bottom by drawn y.
    static func mapOrder(_ spots: [SpotMapSpot]) -> [SpotMapSpot] {
        spots.enumerated().sorted { a, b in
            if abs(a.element.x - b.element.x) > 1e-6 { return a.element.x < b.element.x }
            if abs(a.element.y - b.element.y) > 1e-6 { return a.element.y < b.element.y }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// `people` in the order their seats read across the picture (each by
    /// their leftmost seat); anyone with no seat in it after, as given.
    public func facesInMapOrder(_ people: [BookingFace], occupants: [String: BookingFace]) -> [BookingFace] {
        var rank: [String: Int] = [:]
        for (index, spot) in partyInMapOrder.enumerated() {
            guard let face = occupants[spot.id], rank[face.id] == nil else { continue }
            rank[face.id] = index
        }
        return people.enumerated().sorted { a, b in
            let left = rank[a.element.id] ?? Int.max
            let right = rank[b.element.id] ?? Int.max
            return left != right ? left < right : a.offset < b.offset
        }.map(\.element)
    }

    /// The capsule's places as a small tag: one to three spot labels in map
    /// order, joined by " + " ("F14 + F15"); `fallback` ("4 seats", or
    /// whatever the host words) past three, or when any label is unknown.
    public func compactPlaces(fallback: String?) -> String? {
        let labels = partyInMapOrder.map(\.label)
        guard (1...Self.compactPlacesMax).contains(labels.count), labels.allSatisfy({ !$0.isEmpty }) else { return fallback }
        return labels.joined(separator: " + ")
    }

    /// The most places the capsule names one by one.
    static let compactPlacesMax = 3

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
        let shown = room.spots.map { spot in
            var spot = spot
            spot.state = party.contains(spot.id) ? .selected : .unavailable
            // No step-free or companion badges: they help a person choose a
            // seat, and on a picture of seats already booked they only crowd
            // the faces. A wheelchair space stays a space. The card's own
            // label says who sits where.
            spot.accessible = false
            spot.companion = false
            return spot
        }
        let whole = framed?.window ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let mine = room.spots.filter { party.contains($0.id) }
        let focus = Self.mean(mine.isEmpty ? room.spots : mine) ?? CGPoint(x: whole.midX, y: whole.midY)
        // The whole room in the box's shape, centred — or, asked for, a
        // close-up of the party's corner of it, which a tap on the card
        // trades for the whole room in a sheet (the web's `partyCloseUp`).
        let partyBounds = Self.bounds(of: mine)
        let pitch = Self.closeUpPitch(of: mine, among: room.spots)
        let framedClose: CGRect? = closeUp && box.width > 0 && box.height > 0
            ? Self.closeUp(room: whole, party: partyBounds, pitch: pitch, box: box)
            : nil
        // The capsule's corner, and its share of the picture.
        let across = box.width > 0 ? min(Double(Self.capsuleSize.width / box.width), 1) : Self.capsuleAcross
        let down = box.height > 0 ? min(Double(Self.capsuleSize.height / box.height), 1) : Self.capsuleDown
        let seats = mine.map { CGPoint(x: $0.x, y: $0.y) }
        let corner = Self.capsuleCorner(window: framedClose ?? whole, seats: seats, pitch: pitch, across: across, down: down)
        // A close-up with floor to spare puts it under the capsule, so the
        // capsule covers no seat (the web's `clearCapsule`).
        let close = framedClose.map { Self.clearCapsule(view: $0, room: whole, pitch: pitch, corner: corner, across: across, down: down) }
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
        // A close-up cut from a bigger room fades out toward the edges it
        // cuts through, never onto the party's own seats, and names the
        // party's row at its ends (or, past the picture, just inside the
        // faded edge), so it reads as a corner of the house — the web's
        // `SpotMapPartyPicture`. Everything here is already in the picture's
        // frame (turned with the room), so the letters stand upright.
        if let close {
            let fade = Self.closeUpFade(view: close, room: whole, pitch: pitch, party: partyBounds)
            self.fade = fade
            let rows = Set(mine.filter { $0.rowLabel.contains(where: \.isLetter) }.map(SpotMapRowLabels.key))
            if rows.isEmpty {
                self.rowLabels = []
            } else {
                let rowPitch = SpotMapRowLabels.pitch(room.spots)
                self.rowLabels = Self.closeUpRowLabels(
                    SpotMapRowLabels.rowEnds(room.spots, pitch: rowPitch).filter { rows.contains($0.key) },
                    view: close,
                    fade: fade,
                    party: mine.map { CGPoint(x: $0.x, y: $0.y) },
                    pitch: rowPitch,
                    halfSize: SpotMapRowLabels.halfSize
                )
            }
        } else {
            self.fade = nil
            self.rowLabels = []
        }
        // A quiet seat inside a faded edge draws no number: its seat thins,
        // but a dark number stays legible longer, and beside a row letter
        // brought in over that edge the two read as one label ("F" by seat
        // 17's "7" read "F7"). The web's picture numbers no quiet seat.
        let fade = self.fade
        self.spots = shown.map { spot in
            guard !party.contains(spot.id), Self.inFade(x: spot.x, y: spot.y, view: window, fade: fade) else { return spot }
            var quiet = SpotMapSpot(
                id: spot.id, label: spot.label, number: "", x: spot.x, y: spot.y, rotation: spot.rotation,
                icon: spot.icon, cellWidth: spot.cellWidth, cellDepth: spot.cellDepth, wheelchair: spot.wheelchair,
                accessible: spot.accessible, companion: spot.companion, state: spot.state
            )
            quiet.rowLabel = spot.rowLabel
            quiet.sectionId = spot.sectionId
            quiet.rowIndex = spot.rowIndex
            return quiet
        }
        self.capsuleCorner = close != nil
            ? corner
            : Self.capsuleCorner(window: window, seats: seats, pitch: pitch, across: across, down: down)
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

    /// The corner the capsule takes: the top trailing, unless it would cover
    /// any part of one of the party's seats, then the first clear corner of
    /// top leading, bottom trailing, bottom leading — the same rule on every
    /// client (the web's `capsuleCorner`). `seats` are the party's spot
    /// centres in the drawn layout, `pitch` their spacing; a seat is its
    /// centre ± half a pitch. `across` and `down` are the capsule's share of
    /// the picture's width and height (its size plus its margin over the
    /// box's).
    public static func capsuleCorner(
        window: CGRect,
        seats: [CGPoint] = [],
        pitch: Double = 0,
        across: Double = capsuleAcross,
        down: Double = capsuleDown
    ) -> SpotMapFraming.Corner {
        let order: [SpotMapFraming.Corner] = [.topTrailing, .topLeading, .bottomTrailing, .bottomLeading]
        return order.first { corner in
            !seats.contains { covers(corner, $0, half: pitch / 2, window: window, across: across, down: down) }
        } ?? .topTrailing
    }

    /// The capsule's size with its margin, in points: what ``capsuleCorner``
    /// keeps clear.
    public static let capsuleSize = CGSize(width: 140, height: 44)

    /// The capsule's share of the picture when the box isn't known,
    /// generously.
    public static let capsuleAcross = 0.5
    public static let capsuleDown = 0.3

    /// Whether a capsule in `corner` would sit over any of a spot centred at
    /// `point`, `half` a pitch each way: its seat and the face on it, not
    /// just its centre.
    static func covers(_ corner: SpotMapFraming.Corner, _ point: CGPoint, half: Double, window: CGRect, across: Double, down: Double) -> Bool {
        guard window.width > 0, window.height > 0 else { return false }
        let left = (point.x - half - window.minX) / window.width
        let right = (point.x + half - window.minX) / window.width
        let top = (point.y - half - window.minY) / window.height
        let bottom = (point.y + half - window.minY) / window.height
        let trailing = corner == .topTrailing || corner == .bottomTrailing
        let lower = corner == .bottomLeading || corner == .bottomTrailing
        let inX = trailing ? right > 1 - across : left < across
        let inY = lower ? bottom > 1 - down : top < down
        return inX && inY
    }

    /// The most a close-up widens to give the capsule floor of its own: the
    /// web's `CAPSULE_ROOM_MAX_GROWTH`.
    static let capsuleRoomMaxGrowth = 1.25

    /// The close-up moved so its spare floor sits under the capsule — the
    /// web's `clearCapsule`. A close-up wider than the room it shows (a
    /// narrow house on a wide card) centred the room with floor either side,
    /// and the capsule in its corner covered the room's last column. The
    /// room moves away from the capsule's side, its ring kept, until the
    /// capsule sits over floor; a little short of floor, the close-up widens
    /// (up to ``capsuleRoomMaxGrowth``, never to the room's whole depth) so
    /// it fits. The same down the card when moving across doesn't clear it.
    public static func clearCapsule(
        view: CGRect, room: CGRect, pitch: Double, corner: SpotMapFraming.Corner, across: Double, down: Double
    ) -> CGRect {
        guard pitch > 0, view.width > 0, view.height > 0 else { return view }
        let around = pitch * aroundPitches
        let trailing = corner == .topTrailing || corner == .bottomTrailing
        let lower = corner == .bottomLeading || corner == .bottomTrailing
        var moved = view
        var cleared = false
        if let x = clearAxis(
            view: (view.minX, view.width), cross: (view.minY, view.height),
            room: (room.minX, room.width), roomCross: (room.minY, room.height),
            around: around, share: across, end: trailing
        ) {
            moved = CGRect(x: x.start, y: x.cross, width: x.size, height: x.crossSize)
            cleared = x.cleared
        }
        if !cleared, let y = clearAxis(
            view: (moved.minY, moved.height), cross: (moved.minX, moved.width),
            room: (room.minY, room.height), roomCross: (room.minX, room.width),
            around: around, share: down, end: lower
        ) {
            moved = CGRect(x: y.cross, y: y.start, width: y.crossSize, height: y.size)
        }
        return moved
    }

    /// One axis of ``clearCapsule(view:room:pitch:corner:across:down:)``:
    /// the close-up along it (and `cross`, the other axis, which grows with
    /// it) moved so the room ends short of the capsule's `share` at the
    /// `end` of the picture, or starts past it at the start, as far as its
    /// floor allows. Nil when it has no floor to spare along this axis.
    private static func clearAxis(
        view: (start: Double, size: Double), cross: (start: Double, size: Double),
        room: (start: Double, size: Double), roomCross: (start: Double, size: Double),
        around: Double, share: Double, end: Bool
    ) -> (start: Double, size: Double, cross: Double, crossSize: Double, cleared: Bool)? {
        let grownStart = room.start - around, grownSize = room.size + around * 2
        guard view.size > grownSize, share < 1 else { return nil }
        let needed = (room.size + around) / (1 - share)
        var size = view.size, crossSize = cross.size, crossStart = cross.start
        if needed > size {
            let growth = needed / size
            let grownCrossStart = roomCross.start - around, grownCrossSize = roomCross.size + around * 2
            // Short of floor by more than the close-up may grow: it only moves.
            if growth <= capsuleRoomMaxGrowth, cross.size * growth < grownCrossSize {
                size = needed
                crossSize = cross.size * growth
                let center = cross.start + cross.size / 2
                crossStart = min(max(center - crossSize / 2, grownCrossStart), grownCrossStart + grownCrossSize - crossSize)
            }
        }
        let start = end
            ? min(grownStart, max(view.start, room.start + room.size - size * (1 - share)))
            : max(grownStart + grownSize - size, min(view.start, room.start - size * share))
        return (start, size, crossStart, crossSize, size >= needed - 1e-9)
    }

    /// Spot pitches of the room shown around the party on each side, and the
    /// fewest across and down: the web's `partyCloseUp` constants.
    static let aroundPitches = 0.5
    static let minAcrossPitches = 3.0
    static let minDownPitches = 3.0
    /// How much larger the spots must draw before the card zooms in.
    static let minGain = 1.15
    /// The largest one spot pitch draws in a close-up, in points: the web's
    /// `MAX_PITCH_SIZE`. A wide card takes in more of the room.
    static let maxPitchSize = 72.0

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
        let most = maxPitchSize / pitch
        if Double(box.width) / width > most {
            width = Double(box.width) / most
            height = Double(box.height) / most
        }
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

    /// Whether a point sits inside one of a close-up's faded edges.
    static func inFade(x: Double, y: Double, view: CGRect, fade: SpotMapCloseUpFade?) -> Bool {
        guard let fade else { return false }
        return (fade.left > 0 && x < view.minX + fade.left)
            || (fade.right > 0 && x > view.maxX - fade.right)
            || (fade.top > 0 && y < view.minY + fade.top)
            || (fade.bottom > 0 && y > view.maxY - fade.bottom)
    }

    /// How deep a close-up's fade runs, in spot pitches, and the most of the
    /// picture's width or height it may take per edge: the web's
    /// `FADE_PITCHES` and `FADE_MAX_SHARE`.
    static let fadePitches = 1.3
    static let fadeMaxShare = 0.32
    /// The top and bottom edges are the card's own hard borders, so they
    /// fade shallower and only to half strength: their depth in pitches,
    /// their most of the picture's height, and their opacity at the edge.
    static let edgeFadePitches = 0.65
    static let edgeFadeMaxShare = 0.2
    static let edgeFadeFloor = 0.5

    /// How strongly the room draws `t` of the way in across a faded edge (0
    /// at the edge, 1 at the fade's inner end). Left and right: clear for
    /// the outer 30%, where a row's letter is brought in, then a smoothstep
    /// to full. Top and bottom: half strength at the edge, a smoothstep to
    /// full.
    static func fadeOpacity(_ t: Double, vertical: Bool) -> Double {
        let t = min(max(t, 0), 1)
        if vertical {
            return edgeFadeFloor + (1 - edgeFadeFloor) * t * t * (3 - 2 * t)
        }
        let u = max(0, (t - 0.3) / 0.7)
        return u * u * (3 - 2 * u)
    }
    /// The party's glow past its seats, in spot pitches: kept out of the fade.
    static let partyClearancePitches = 0.15

    /// How far in from each edge the close-up `view` of `room` fades the room
    /// out — the web's `closeUpFade`. Only on an edge where the close-up cuts
    /// through the room (the room's own edge has nothing more to hint at);
    /// never more than a third of the picture across, so a narrow close-up
    /// keeps its middle crisp; shallower on the top and bottom, the card's
    /// own hard borders (``edgeFadePitches``); and never onto `party`'s seats: each edge's
    /// fade stops short of them and their glow, so the seats the picture is
    /// about are drawn at full strength on every side. Nil when nothing fades.
    public static func closeUpFade(view: CGRect, room: CGRect, pitch: Double, party: CGRect?) -> SpotMapCloseUpFade? {
        guard pitch > 0 else { return nil }
        // A hair of slack: a close-up slid against the wall lands on it exactly.
        let slack = pitch * 0.05
        let across = min(pitch * fadePitches, view.width * fadeMaxShare)
        let down = min(pitch * edgeFadePitches, view.height * edgeFadeMaxShare)
        // How far each edge may fade before it reaches the party.
        let clearance = pitch * partyClearancePitches
        func clear(_ distance: Double) -> Double { max(0, distance - clearance) }
        let limit = party.map {
            (left: clear($0.minX - view.minX), right: clear(view.maxX - $0.maxX),
             top: clear($0.minY - view.minY), bottom: clear(view.maxY - $0.maxY))
        } ?? (left: .infinity, right: .infinity, top: .infinity, bottom: .infinity)
        let fade = SpotMapCloseUpFade(
            left: view.minX > room.minX + slack ? min(across, limit.left) : 0,
            right: view.maxX < room.maxX - slack ? min(across, limit.right) : 0,
            top: view.minY > room.minY + slack ? min(down, limit.top) : 0,
            bottom: view.maxY < room.maxY - slack ? min(down, limit.bottom) : 0
        )
        return fade.left + fade.right + fade.top + fade.bottom > 0 ? fade : nil
    }

    /// The party's own rows' letters for a close-up — the web's
    /// `closeUpRowLabels`: "E" at the left end of the row they sit in (in
    /// the picture's frame), the right end only when the left one is left
    /// out, and no other row's. A letter whose row runs on past the picture is brought in
    /// to just inside the edge it was cut off by, over the faded seats there;
    /// one that would then sit on the party's own seats, on an edge the
    /// close-up doesn't fade (over a seat drawn at full strength), or on
    /// another of its row's letters, is left out. All in the picture's frame.
    public static func closeUpRowLabels(
        _ labels: [SpotMapRowLabel],
        view: CGRect,
        fade: SpotMapCloseUpFade?,
        party: [CGPoint],
        pitch: Double,
        halfSize: Double
    ) -> [SpotMapRowLabel] {
        let inset = halfSize + pitch * 0.12
        let left = view.minX + inset
        let right = view.maxX - inset
        let top = view.minY + inset
        let bottom = view.maxY - inset
        var placed: [SpotMapRowLabel] = []
        // Left end first: a row's right end is only its fallback.
        let leftFirst = labels.enumerated().sorted { a, b in
            a.element.x != b.element.x ? a.element.x < b.element.x : a.offset < b.offset
        }.map(\.element)
        for label in leftFirst {
            if placed.contains(where: { $0.key == label.key }) { continue }
            let x = min(max(label.x, left), right)
            let y = min(max(label.y, top), bottom)
            // Brought in over an edge the close-up draws at full strength, it
            // would sit on a seat there: leave it out.
            if (x > label.x && (fade?.left ?? 0) <= 0)
                || (x < label.x && (fade?.right ?? 0) <= 0)
                || (y > label.y && (fade?.top ?? 0) <= 0)
                || (y < label.y && (fade?.bottom ?? 0) <= 0) {
                continue
            }
            if party.contains(where: { hypot($0.x - x, $0.y - y) < pitch * 0.5 + halfSize }) { continue }
            placed.append(SpotMapRowLabel(key: label.key, label: label.label, x: x, y: y))
        }
        return placed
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
    /// The step a close-up is framed in: the rows' typical gap, as the web
    /// frames it (`spotPitchOf`), wherever the spots name their rows. The
    /// party's nearest neighbour stood in for it, so a seat set half a pitch
    /// beside the party framed the card twice as close as the web's.
    static func closeUpPitch(of party: [SpotMapSpot], among spots: [SpotMapSpot]) -> Double {
        spots.contains(where: { !$0.rowLabel.isEmpty }) ? SpotMapRowLabels.pitch(spots) : pitch(of: party, among: spots)
    }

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
                var turned = SpotMapSpot(
                    id: spot.id, label: spot.label, number: spot.number, x: spot.y, y: -spot.x,
                    rotation: spot.rotation - 90, icon: spot.icon, cellWidth: spot.cellWidth, cellDepth: spot.cellDepth,
                    wheelchair: spot.wheelchair, accessible: spot.accessible, companion: spot.companion, state: spot.state
                )
                turned.rowLabel = spot.rowLabel
                turned.sectionId = spot.sectionId
                turned.rowIndex = spot.rowIndex
                return turned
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

/// A close-up's fade, as the room's mask: opaque in the middle, falling away
/// across each faded edge on an eased curve so the seats trail off rather
/// than meeting a visible band (``SpotMapPartyLayout/fadeOpacity(_:vertical:)``)
/// — to nothing at the left and right, to half at the top and bottom. The
/// web's `CloseUpFadeMask`; the two directions multiply.
private struct CloseUpFadeMask: View {
    let fade: SpotMapCloseUpFade
    let window: CGRect

    var body: some View {
        LinearGradient(stops: Self.ramp(fade.left, fade.right, window.width, vertical: false), startPoint: .leading, endPoint: .trailing)
            .mask {
                LinearGradient(stops: Self.ramp(fade.top, fade.bottom, window.height, vertical: true), startPoint: .top, endPoint: .bottom)
            }
    }

    private static let steps: [Double] = [0, 0.15, 0.3, 0.5, 0.65, 0.8, 1]

    /// The stops along one direction: in from the start edge, then the end.
    static func ramp(_ start: Double, _ end: Double, _ length: Double, vertical: Bool) -> [Gradient.Stop] {
        func ease(_ t: Double) -> Double { SpotMapPartyLayout.fadeOpacity(t, vertical: vertical) }
        guard length > 0 else { return [.init(color: .black, location: 0), .init(color: .black, location: 1)] }
        var stops: [Gradient.Stop] = []
        if start > 0 {
            for t in steps { stops.append(.init(color: .black.opacity(ease(t)), location: t * start / length)) }
        } else {
            stops.append(.init(color: .black, location: 0))
        }
        if end > 0 {
            for t in steps.reversed() { stops.append(.init(color: .black.opacity(ease(t)), location: 1 - t * end / length)) }
        } else {
            stops.append(.init(color: .black, location: 1))
        }
        return stops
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
