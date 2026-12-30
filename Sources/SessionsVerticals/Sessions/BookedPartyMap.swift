import Foundation
import SwiftUI
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// The booked view's first card on a session with a map — the web's
// `BookedHeroArea` (`SessionSheet.tsx`): the room with only the party's spots
// lit and their faces on them (`SpotMapPartyPreview`), the party's faces and
// places on the corner away from them.

extension Seat {
    /// The seat as the shared renderer draws it, keyed by its bare id so a
    /// party's ids (bare everywhere in the buyer apps) find it.
    func partySpot(fallbackCell: Double) -> SpotMapSpot {
        var spot = SpotMapSpot(
            id: bareId,
            label: label,
            number: number,
            x: x,
            y: y,
            rotation: rotation,
            icon: icon,
            cellWidth: cell?.width ?? fallbackCell,
            cellDepth: cell?.depth ?? fallbackCell,
            wheelchair: wheelchair,
            accessible: accessible,
            companion: kind == "companion",
            state: .unavailable
        )
        // A close-up names the party's own row at its ends.
        spot.rowLabel = rowLabel
        spot.sectionId = sectionId
        spot.rowIndex = rowIndex
        return spot
    }
}

extension SeatMapStage {
    /// The stage at its authored place and angle, for the party preview.
    var partyStage: SpotMapStageShape {
        SpotMapStageShape(
            x: x, y: y, width: width, depth: depth,
            label: label ?? L10n.string(isScreen ? "showtimes.screen" : "showtimes.stage"),
            rotation: rotation, icon: icon, labelDisplay: labelDisplay
        )
    }
}

/// A booked party's room, ready to draw: the map, the party's spots (bare
/// ids), who is on which, and the words for the capsule.
struct BookedPartyRoom: Equatable {
    let room: SpotMapPartyPreview.Room
    let party: Set<String>
    let occupants: [String: BookingFace]
    let people: [BookingFace]
    let places: String?
    let whoSitsWhere: String

    /// Nil when the party holds no spot on a loaded map.
    init?(
        seats: [Seat],
        radius: Double,
        stage: SeatMapStage?,
        markings: [SpotMapMarking],
        party: [String],
        occupants: [String: BookingFace],
        people: [BookingFace],
        saysSeats: Bool
    ) {
        let mine = Set(party).intersection(seats.map(\.bareId))
        guard !mine.isEmpty else { return nil }
        let fallback = radius * 2 / SpotIconDrawing.fill
        room = SpotMapPartyPreview.Room(
            spots: seats.map { $0.partySpot(fallbackCell: fallback) },
            stage: stage?.partyStage,
            markings: markings
        )
        self.party = mine
        self.occupants = occupants.filter { mine.contains($0.key) }
        self.people = people
        let held = seats.filter { mine.contains($0.bareId) }
        places = partyPlaces(held.map(\.label), seats: saysSeats)
        whoSitsWhere = held.compactMap { seat in
            occupants[seat.bareId].map { "\($0.name), \(bookedSeatName(seat))" }
        }.joined(separator: "; ")
    }
}

/// A booked seat as VoiceOver reads it on the booked card: its label and the
/// kind its access badge would show ("E3, accessible"), as the web's booked
/// card and the picker's map name it. The card's close-up draws no badges,
/// so the words carry them. A companion is its `kind`, as the map's badge and
/// the web and Android cards decide it, not its pairing.
func bookedSeatName(_ seat: Seat) -> String {
    if seat.wheelchair {
        L10n.format("bookedMap.spotWheelchair %@", seat.label)
    } else if seat.kind == "companion" && seat.accessible {
        L10n.format("bookedMap.spotAccessibleCompanion %@", seat.label)
    } else if seat.kind == "companion" {
        L10n.format("bookedMap.spotCompanion %@", seat.label)
    } else if seat.accessible {
        L10n.format("bookedMap.spotStepFree %@", seat.label)
    } else {
        seat.label
    }
}

extension BookedPartyRoom {
    /// The card itself.
    var preview: SpotMapPartyPreview {
        SpotMapPartyPreview(
            room: room,
            party: party,
            occupants: occupants,
            people: people,
            places: places,
            accessibilityLabel: [places, whoSitsWhere.isEmpty ? nil : whoSitsWhere].compactMap { $0 }.joined(separator: ". ")
        )
    }
}

extension SessionBookingModel {
    /// The booking just made, on the room it was made on: the seats picked,
    /// the viewer's face on the first and each named guest's on theirs —
    /// the web's `partyOccupants`. Nil off a map, or before any seat was.
    var justBookedRoom: BookedPartyRoom? {
        guard let detail, !layout.isEmpty, !bookedSeatIds.isEmpty else { return nil }
        let attendee = bookedAttendee ?? self.attendee
        // Every place in the party gets a face: a name the account hasn't
        // given reads "You", an unnamed guest "Guest 2" (the web's
        // `partyOccupants`), never a "?".
        let viewer = BookingFace(
            id: "primary",
            name: attendee == .myself
                ? (detail.viewerName?.nilIfBlank ?? viewerNameSeen?.nilIfBlank ?? L10n.string("session.party.you"))
                : (guestName.nilIfBlank ?? L10n.string("session.party.guest \(1)")),
            url: attendee == .myself ? (detail.viewerAvatarURL ?? viewerAvatarSeen) : nil
        )
        let guests = party.guests.enumerated().map { index, guest in
            BookingFace(
                id: "guest-\(index)",
                name: guest.name.nilIfBlank ?? L10n.string("session.party.guest \(index + (attendee == .myself ? 1 : 2))")
            )
        }
        let people = [viewer] + guests
        var occupants: [String: BookingFace] = [:]
        for (index, spot) in bookedPartySpots.enumerated() {
            guard let spot, index < people.count, !people[index].name.isEmpty || people[index].url != nil else { continue }
            occupants[spot] = people[index]
        }
        if occupants.isEmpty, let first = bookedSeatIds.first, attendee == .myself {
            occupants[first] = viewer
        }
        // Booked for a guest beside a place of the viewer's own: the
        // viewer's spot is lit with their face too, so the map reads as
        // the party it is — the session page's booked map, which lights
        // every spot the viewer's account holds.
        var party = bookedSeatIds
        var shown = people
        if attendee == .guest, let own = detail.bookedSeatId, !party.contains(own) {
            let me = BookingFace(
                id: "viewer",
                name: detail.viewerName?.nilIfBlank ?? viewerNameSeen?.nilIfBlank ?? L10n.string("session.party.you"),
                url: detail.viewerAvatarURL ?? viewerAvatarSeen
            )
            party.insert(own, at: 0)
            occupants[own] = me
            shown.insert(me, at: 0)
        }
        return BookedPartyRoom(
            seats: layout,
            radius: layoutRadius,
            stage: seatStage,
            markings: seatMarkings,
            party: party,
            occupants: occupants,
            people: shown,
            saysSeats: detail.saysTicketsForPlaces
        )
    }

    /// The face on the booker's place in the booked room: the booking's
    /// participant as the server names it to the viewer (`Participant.name`),
    /// which is the viewer's own account name on their own record and the
    /// record's name on anyone else's — a child staff filed under the
    /// viewer's address keeps the child's. The viewer's photo goes only on a
    /// place that names them; a place shared with the viewer is someone
    /// else's. With no name at all it reads "You".
    static func bookedViewerFace(viewerName: String?, viewerAvatarURL: URL?, bookerName: String?, sharedWithViewer: Bool) -> BookingFace {
        let record = bookerName?.nilIfBlank
        let own = sharedWithViewer ? nil : viewerName?.nilIfBlank
        let namesViewer = !sharedWithViewer && (record == nil || record == own)
        return BookingFace(
            id: "viewer",
            name: record ?? own ?? L10n.string("session.party.you"),
            url: namesViewer ? viewerAvatarURL : nil
        )
    }

    /// The room a booking already made sits on, read fresh for the session
    /// page's booked view: the map, the spots the viewer's account holds on
    /// it (`viewerSpotIds`, every place of theirs and their guests'), and
    /// each place's person from `booking`'s tickets. Reads the same two
    /// documents the picker does, with no holder key — the booked view never
    /// holds a spot, and a key that holds nothing reads the same room — so
    /// both answers are kept for ``keptBookedRoom(host:sessionId:booking:guests:)``.
    /// The sections are read side by side.
    static func bookedRoom(host: VerticalsHost, sessionId: ID, booking: ManagedBooking?, guests: [BookedGuest] = []) async throws -> BookedPartyRoom? {
        let data = try await host.client.run(bookedSessionQuery(sessionId))
        guard let detail = bookedDetail(data) else { return nil }
        let sections = detail.sections.filter(\.assigned)
        let client = host.client
        // A few at a time: a class has one or two sections, an arena dozens.
        let answers = try await withThrowingTaskGroup(of: (Int, SessionSectionSpotsQuery.Data).self) { group in
            var next = 0
            func start() {
                guard next < sections.count else { return }
                let index = next, section = sections[index]
                next += 1
                group.addTask {
                    (index, try await client.run(BookedSectionSpotsQuery(sessionId: sessionId, section: section.id)))
                }
            }
            for _ in 0..<min(Self.bookedSectionReads, sections.count) { start() }
            // Each in its section's place, whichever lands first.
            var answers = [SessionSectionSpotsQuery.Data?](repeating: nil, count: sections.count)
            for try await (index, answer) in group {
                answers[index] = answer
                start()
            }
            return answers.compactMap { $0 }
        }
        return bookedRoom(host: host, detail: detail, sections: answers, booking: booking, guests: guests)
    }

    /// The room as it was last read, from the client's kept answers alone —
    /// synchronous, so the booked card can open on it before its first frame,
    /// across launches. Nil when either read was never kept for this viewer,
    /// or was kept more than a day ago (the response cache's max age).
    @MainActor static func keptBookedRoom(host: VerticalsHost, sessionId: ID, booking: ManagedBooking?, guests: [BookedGuest] = []) -> BookedPartyRoom? {
        guard let data = host.client.cached(bookedSessionQuery(sessionId)),
              let detail = bookedDetail(data) else { return nil }
        var answers: [SessionSectionSpotsQuery.Data] = []
        for section in detail.sections where section.assigned {
            guard let answer = host.client.cached(BookedSectionSpotsQuery(sessionId: sessionId, section: section.id)) else { return nil }
            answers.append(answer)
        }
        return bookedRoom(host: host, detail: detail, sections: answers, booking: booking, guests: guests)
    }

    /// How many of the booked room's section reads run at once.
    static let bookedSectionReads = 4

    private static func bookedSessionQuery(_ sessionId: ID) -> SessionBookingQuery {
        SessionBookingQuery(variables: .init(id: sessionId, spotHolderKey: nil, forGuest: false))
    }

    /// The session as the booked room reads it; nil off a map.
    private static func bookedDetail(_ data: SessionBookingQuery.Data) -> BookableSession? {
        guard let session = data.session,
              let detail = BookableSession(data: session, me: data.me, botChallengeSiteKey: data.services?.botChallenge.siteKey),
              !detail.sections.isEmpty else { return nil }
        return detail
    }

    private static func bookedRoom(
        host: VerticalsHost,
        detail: BookableSession,
        sections: [SessionSectionSpotsQuery.Data],
        booking: ManagedBooking?,
        guests: [BookedGuest]
    ) -> BookedPartyRoom? {
        var seats: [Seat] = []
        var owned: [String] = []
        for (section, spots) in zip(detail.sections.filter(\.assigned), sections) {
            guard let spotMap = spots.session?.spotMap else { continue }
            owned += spotMap.viewerSpotIds.map { SpotIds.bare($0.rawValue) }
            seats += SeatLayout(
                spots: spotMap.map.spots,
                unavailable: spotMap.unavailable,
                viewerHeld: [],
                viewerOwned: spotMap.viewerSpotIds,
                selected: [],
                sectionId: section.id,
                blocks: detail.spotBlocks
            ).seats
        }
        let viewer = bookedViewerFace(
            viewerName: detail.viewerName,
            viewerAvatarURL: detail.viewerAvatarURL,
            bookerName: booking?.bookerName,
            sharedWithViewer: booking?.isSharedWithViewer == true
        )
        var occupants: [String: BookingFace] = [:]
        var people: [BookingFace] = [viewer]
        if let booking {
            if booking.tickets.isEmpty, let spot = booking.spotId {
                occupants[SpotIds.bare(spot.rawValue)] = viewer
            }
            for (index, ticket) in booking.tickets.enumerated() {
                let named = ticket.participantName?.nilIfBlank
                let isViewer = ticket.participantId == booking.bookerParticipantId || (named == nil && index == 0)
                let face = isViewer
                    ? viewer
                    : named.map { BookingFace(id: ticket.id.rawValue, name: $0, url: ticket.avatarURL, thumbHash: ticket.avatarThumbHash) }
                if let face, !isViewer { people.append(face) }
                guard let face else { continue }
                // By the spot's id: two sections can each have a spot "4".
                if let spot = ticket.spotId {
                    let bare = SpotIds.bare(spot.rawValue)
                    if owned.contains(bare) { occupants[bare] = face }
                } else if let label = ticket.spotLabel,
                          let seat = seats.first(where: { $0.label == label && owned.contains($0.bareId) }) {
                    occupants[seat.bareId] = face
                }
            }
            // Unnamed places still count in the capsule's +N.
            let unnamed = booking.tickets.count - people.count
            if unnamed > 0 {
                people += (0..<unnamed).map { BookingFace(id: "place-\($0)", name: "") }
            }
        }
        // The guests the viewer booked on bookings of their own: their faces
        // on the spots they hold, as the web's booked hero draws them.
        for guest in guests {
            let face = guest.face(origin: host.webOrigin)
            people.append(face)
            if let spot = guest.spotId, owned.contains(spot) {
                occupants[spot] = face
            } else if let label = guest.spotLabel,
                      let seat = seats.first(where: { $0.label == label && owned.contains($0.bareId) && occupants[$0.bareId] == nil }) {
                occupants[seat.bareId] = face
            }
        }
        return BookedPartyRoom(
            seats: seats,
            radius: SeatLayout(seats: seats).seatRadius,
            stage: detail.stage,
            markings: detail.markings,
            party: owned,
            occupants: occupants,
            people: people,
            saysSeats: detail.saysTicketsForPlaces
        )
    }
}

/// The booked room each session last drew, for the app's run: a page opened
/// again, or straight after its booking sheet closes (which leaves the room
/// it just drew here), draws the room at once rather than a skeleton, then
/// confirms it with a fresh read. A session not drawn yet this run is looked
/// up in the client's kept answers, so a page seen before a relaunch opens on
/// its room too.
@MainActor enum BookedRoomCache {
    static var rooms: [String: BookedPartyRoom] = [:]

    /// The room to open on: this run's, else the one built from the kept
    /// answers, which then stands as this run's. A miss is cheap (nothing on
    /// disk, or the viewer not known yet) and is asked again on the next
    /// draw, until the fresh read lands.
    static func room(for sessionId: ID, host: VerticalsHost, booking: ManagedBooking?, guests: [BookedGuest]) -> BookedPartyRoom? {
        if let room = rooms[sessionId.rawValue] { return room }
        let kept = SessionBookingModel.keptBookedRoom(host: host, sessionId: sessionId, booking: booking, guests: guests)
        if let kept { rooms[sessionId.rawValue] = kept }
        return kept
    }
}

/// The session page's booked map: drawn once the room is read — at once when
/// it was read before, in this run or an earlier one — and at its fixed
/// height from the start when the booking is known to hold spots, so the
/// card under it never moves.
struct BookedPartyMapArea: View {
    let sessionId: ID
    let management: BookingManagementModel?
    /// The guests the viewer booked on their own bookings, faced on their spots.
    var guests: [BookedGuest] = []

    @Environment(VerticalsHost.self) private var host
    @State private var room: BookedPartyRoom?
    /// The room's shape and the party's spots in it, read alongside the room
    /// and drawn until it lands.
    @State private var outline: BookedRoomOutline?
    /// The outline kept from an earlier read, looked up once per page.
    @State private var keptOutline = KeptOutline()
    @State private var loaded = false
    @State private var showsWholeMap = false

    init(sessionId: ID, management: BookingManagementModel?, guests: [BookedGuest] = []) {
        self.sessionId = sessionId
        self.management = management
        self.guests = guests
    }

    private var holdsSpots: Bool { management?.onSpotMap == true }

    var body: some View {
        // The fresh read once it lands; before it, the room last drawn. This
        // run's room shows even before the booking is known (the booking
        // sheet hands its room on as it closes, while the new booking still
        // loads); the kept answers are only looked up once it holds spots.
        let shown = room ?? (holdsSpots
            ? BookedRoomCache.room(for: sessionId, host: host, booking: management?.booking, guests: guests)
            : BookedRoomCache.rooms[sessionId.rawValue])
        Group {
            if let room = shown {
                // A close-up of the party's corner of the room; a tap
                // anywhere on it opens the whole room, as the web's card does.
                room.preview
                    .closeUp(opening: { showsWholeMap = true }, label: L10n.string("bookedMap.openWholeMap"))
                    .sessionsPeek {
                        Button { showsWholeMap = true } label: {
                            Label(L10n.string("bookedMap.heading"), systemImage: "map")
                        }
                    } preview: {
                        BookedRoomPeek(room: room)
                    }
                    .transition(.opacity)
                    // Opened from the card or from the check-in step's Spot map.
                    .sheet(isPresented: Binding(
                        get: { showsWholeMap || management?.showsSpotMap == true },
                        set: { shown in
                            showsWholeMap = shown
                            if !shown { management?.showsSpotMap = false }
                        }
                    )) {
                        BookedWholeMapSheet(room: room)
                    }
            } else if holdsSpots, !loaded {
                // The room's outline with the party lit, read or kept; the
                // bare box only while nothing at all is known of the room.
                if let outline = outline ?? keptOutline.value(host: host, sessionId: sessionId) {
                    outline.preview
                        .transition(.opacity)
                } else {
                    BookedPartyMapSkeleton()
                }
            }
        }
        .sessionsAnimation(value: shown)
        .sessionsAnimation(value: outline)
        .task(id: TaskKey(booking: management?.booking?.id, holdsSpots: holdsSpots, guests: guests)) {
            // Beside the room's own reads, one small read of its shape, which
            // lands first; never when a room is already drawn.
            guard holdsSpots, shown == nil else { return }
            let read = try? await SessionBookingModel.bookedRoomOutline(host: host, sessionId: sessionId)
            guard !Task.isCancelled, room == nil, let read else { return }
            outline = read
        }
        .task(id: TaskKey(booking: management?.booking?.id, holdsSpots: holdsSpots, guests: guests)) {
            guard holdsSpots else { return }
            do {
                let next = try await SessionBookingModel.bookedRoom(host: host, sessionId: sessionId, booking: management?.booking, guests: guests)
                guard !Task.isCancelled else { return }
                room = next
                BookedRoomCache.rooms[sessionId.rawValue] = next
            } catch {
                // A failed read keeps the room already drawn, if any.
                guard !error.isCancellation else { return }
                room = room ?? BookedRoomCache.rooms[sessionId.rawValue]
            }
            loaded = true
        }
    }

    /// The kept outline, decoded and expanded on the first draw that needs
    /// it and remembered, rather than on every draw until the room lands. A
    /// reference, so remembering it from `body` invalidates nothing.
    @MainActor final class KeptOutline {
        private var looked = false
        private var kept: BookedRoomOutline?

        func value(host: VerticalsHost, sessionId: ID) -> BookedRoomOutline? {
            if !looked {
                looked = true
                kept = SessionBookingModel.keptBookedRoomOutline(host: host, sessionId: sessionId)
            }
            return kept
        }
    }

    private struct TaskKey: Hashable {
        let booking: ID?
        let holdsSpots: Bool
        let guests: [BookedGuest]
    }
}

/// The booked map's card before its room has ever been read: the card's own
/// frame, size and corners, shimmering, and nothing drawn in it. What the room
/// holds — reformers or bikes, one row or ten, which corner the party sits
/// in — isn't known yet, so it draws no spots rather than a room that isn't
/// the one coming; the map fades in over the same box, so nothing under it
/// moves. A room read in this run, or kept from the last day's reads (the
/// response cache's max age), never shows this: it opens on that room. Nor
/// does one whose outline is known (``BookedRoomOutline``): it opens on the
/// room's shape with the party lit.
struct BookedPartyMapSkeleton: View {
    @Environment(\.brandTheme) private var brand

    var body: some View {
        let card = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        // The shared card skeleton, so it takes a surface's skeleton tint
        // like every other placeholder on the page, over the map's own
        // ground and hairline (`SpotMapGround`), so the card the map fades
        // into is already the map's colour.
        SkeletonView(cornerRadius: \.card)
            .background(card.spotMapGround(brand))
            .overlay {
                card.strokeBorder(SpotMapGround.hairline(brand), lineWidth: 1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: SpotMapPartyPreview.height)
            .clipShape(card)
            .accessibilityHidden(true)
    }
}

/// The whole room, read-only, with the party's spots lit: what the booked
/// card's close-up opens. Drawn by the picker's own renderer, upright and
/// centred, framed round the whole room at the height the sheet gives it: it
/// fills the sheet under a solid bar, at either detent, rather than a fixed
/// height that left a large phone's sheet half empty.
struct BookedWholeMapSheet: View {
    let room: BookedPartyRoom

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                // Upright, as the card and the picker drew it: the sheet's
                // box changes shape between its detents, and a room that
                // turned with it moved the buyer's spot under their finger.
                room.preview
                    .upright()
                    .drawnHeight(max(proxy.size.height - SessionsSpacing.md - SessionsSpacing.lg, SpotMapPartyPreview.height))
                    .padding(.horizontal, SessionsSpacing.lg)
                    .padding(.top, SessionsSpacing.md)
            }
            .navigationTitle(room.places ?? L10n.string("bookedMap.heading"))
            .navigationBarTitleDisplayMode(.inline)
            // A solid bar in the sheet's own surface: the title and X sat
            // on a translucent bar over the top of the map.
            .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                // It only shows the map: the X closes it.
                SessionsCloseToolbarItem()
            }
        }
        // The brand's own surface and scheme, as `VerticalsRoute`'s sheets
        // take them: the system's glass read as a light grey slab over a
        // dark brand's page.
        .brandTheme(brand)
        .tint(brand.accentTextColor)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .presentationDetents([.medium, .large])
    }
}
