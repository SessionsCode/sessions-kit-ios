import Foundation
import SwiftUI
import SessionsDesignSystem
import SessionsModels

// The booked view's first card on a session with a map — the web's
// `BookedHeroArea` (`SessionSheet.tsx`): the room with only the party's spots
// lit and their faces on them (`SpotMapPartyPreview`), the party's faces and
// places on the corner away from them.

extension Seat {
    /// The seat as the shared renderer draws it, keyed by its bare id so a
    /// party's ids (bare everywhere in the buyer apps) find it.
    func partySpot(fallbackCell: Double) -> SpotMapSpot {
        SpotMapSpot(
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
            occupants[seat.bareId].map { "\($0.name), \(seat.label)" }
        }.joined(separator: "; ")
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
    /// documents the picker does, under a key of its own that holds nothing.
    static func bookedRoom(host: VerticalsHost, sessionId: ID, booking: ManagedBooking?, guests: [BookedGuest] = []) async throws -> BookedPartyRoom? {
        let data = try await host.client.run(SessionBookingQuery(variables: .init(
            id: sessionId,
            spotHolderKey: UUID().uuidString,
            forGuest: false
        )))
        guard let session = data.session,
              let detail = BookableSession(data: session, me: data.me, botChallengeSiteKey: data.services?.botChallenge.siteKey),
              !detail.sections.isEmpty else { return nil }
        var seats: [Seat] = []
        var owned: [String] = []
        for section in detail.sections where section.assigned {
            let spots = try await host.client.run(SessionSectionSpotsQuery(variables: .init(
                id: sessionId,
                section: EntityRef(id: section.id),
                spotHolderKey: UUID().uuidString
            )))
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
/// confirms it with a fresh read.
@MainActor enum BookedRoomCache {
    static var rooms: [String: BookedPartyRoom] = [:]
}

/// The session page's booked map: drawn once the room is read, at its fixed
/// height from the start when the booking is known to hold spots, so the
/// card under it never moves.
struct BookedPartyMapArea: View {
    let sessionId: ID
    let management: BookingManagementModel?
    /// The guests the viewer booked on their own bookings, faced on their spots.
    var guests: [BookedGuest] = []

    @Environment(VerticalsHost.self) private var host
    @State private var room: BookedPartyRoom?
    @State private var loaded = false
    @State private var showsWholeMap = false

    init(sessionId: ID, management: BookingManagementModel?, guests: [BookedGuest] = []) {
        self.sessionId = sessionId
        self.management = management
        self.guests = guests
        // The room this session last drew, handed on from the booking sheet
        // or an earlier visit: no skeleton while the fresh read lands.
        _room = State(initialValue: BookedRoomCache.rooms[sessionId.rawValue])
    }

    private var holdsSpots: Bool { management?.onSpotMap == true }

    var body: some View {
        Group {
            if let room {
                // A close-up of the party's corner of the room; a tap
                // anywhere on it opens the whole room, as the web's card does.
                room.preview
                    .closeUp(opening: { showsWholeMap = true }, label: L10n.string("bookedMap.openWholeMap"))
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
                BookedPartyMapSkeleton()
            }
        }
        .sessionsAnimation(value: room)
        .task(id: TaskKey(booking: management?.booking?.id, holdsSpots: holdsSpots, guests: guests)) {
            guard holdsSpots else { return }
            let next = try? await SessionBookingModel.bookedRoom(host: host, sessionId: sessionId, booking: management?.booking, guests: guests)
            if !Task.isCancelled {
                room = next
                loaded = true
                BookedRoomCache.rooms[sessionId.rawValue] = next
            }
        }
    }

    private struct TaskKey: Hashable {
        let booking: ID?
        let holdsSpots: Bool
        let guests: [BookedGuest]
    }
}

/// The booked map's card while its room is read: the card's own frame, size
/// and corners, with three rows of the shared skeleton's spots across it, as
/// the close-up draws the party's row and a row either side. It stands in for
/// a map, at the map's size, so the room swaps in without the page moving.
struct BookedPartyMapSkeleton: View {
    @Environment(\.brandTheme) private var brand

    /// Rows down the card, as the close-up shows at the least.
    private static let rows = 3

    var body: some View {
        let card = RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        card
            .fill(brand.surfacePrimaryText.opacity(0.05))
            .overlay {
                GeometryReader { proxy in
                    let pitch = proxy.size.height / CGFloat(Self.rows)
                    let side = pitch * 0.78
                    // A spot's silhouette, upright and narrower than its row
                    // is deep — a reformer, a bike, a mat or a seat all read
                    // as it — never a disc the room then swaps for reformers.
                    let across = side * 0.5
                    // Odd, so one column sits on the card's centre line, as
                    // the party's spot does in the close-up.
                    let columns = Int((proxy.size.width / (across * 2)).rounded(.up)) | 1
                    VStack(spacing: pitch - side) {
                        ForEach(0..<Self.rows, id: \.self) { _ in
                            HStack(spacing: across) {
                                ForEach(0..<columns, id: \.self) { _ in
                                    SkeletonView()
                                        .frame(width: across, height: side)
                                }
                            }
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .overlay {
                card.strokeBorder(brand.surfacePrimaryText.opacity(0.1), lineWidth: 1)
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
