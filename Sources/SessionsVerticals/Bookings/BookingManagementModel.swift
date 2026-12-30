import Foundation
import Observation
import SessionsGraphQL
import SessionsModels

/// One place on the party, as the booking's own actions read it.
public struct ManagedTicket: Identifiable, Sendable, Hashable {
    public let id: ID
    /// 1-based, for a seat that names nobody.
    public let number: Int
    public let participantId: ID?
    public let participantName: String?
    public let avatarURL: URL?
    public let avatarThumbHash: String?
    /// The ticket type it was sold at ("Adult").
    public let typeName: String?
    public let spotLabel: String?
    public let rowLabel: String?
    public let seatLabel: String?
    public let checkedIn: Bool
    public let shareURL: URL?
    public let shareExpiresAt: Date?
    public let appleWalletURL: URL?
    public let googleWalletURL: URL?
    /// The price it was sold at, and how many of it go together: a group
    /// rate's tickets are given back a whole set at a time.
    public var priceId: ID? = nil
    public var quantityStep: Int = 1
    /// The spot it holds, which the booked room puts its face on.
    public var spotId: ID? = nil

    /// "Row F, Seat 12", the person it names, or "Ticket 2".
    public var title: String {
        if let rowLabel, let seatLabel {
            return String(format: L10n.string("tickets.seatName %@ %@"), rowLabel, seatLabel)
        }
        if let participantName, !participantName.isEmpty { return participantName }
        return String(format: L10n.string("tickets.ticketName %lld"), number)
    }
}

/// The viewer's booking, as the card's menu and the door button need it.
public struct ManagedBooking: Sendable, Hashable {
    public let id: ID
    public let status: String
    public let admissions: Int
    public let checkedIn: Bool
    public let attendanceResponse: String?
    public let reschedulableUntil: Date?
    /// Somebody shared this place with the viewer: theirs to use, not to change.
    public let isSharedWithViewer: Bool
    public let spotId: ID?
    public let spotLabel: String?
    public let bookerParticipantId: ID?
    public let bookerName: String?
    public let appleWalletURL: URL?
    public let googleWalletURL: URL?
    public let ticketsAppleWalletURL: URL?
    public let ticketsGoogleWalletURL: URL?
    public let tickets: [ManagedTicket]
    public let sessionId: ID?
    public let sessionName: String
    public let startAt: Date?
    public let endAt: Date?
    public let spotChangesUntil: Date?
    public let asksToConfirm: Bool
    /// A performance: its places are tickets, shown at the door one by one.
    /// A class's seated spot is still checked in with one code.
    public var isPerformance = false
    public let businessHandle: String?
    public let businessName: String?
    /// The business's brand icon — the mark its header and app icon show —
    /// at the centre of every check-in code. Nil draws its initials there.
    public var businessIconURL: URL? = nil
    public var businessIconThumbHash: String? = nil
    /// The business's currency, which every amount on the booking is in.
    public let currency: String
    /// The zone the session's times are read in: the device's own (#4086).
    public let timeZone: TimeZone
    /// The business and the session's staff the viewer can review, or has —
    /// the web's `#reviewTargets`.
    public let reviewTargets: [ReviewTarget]
    /// What the viewer may cancel themselves, under the business's policy:
    /// `anyTickets`, `wholeBooking` (no giving back single tickets), or
    /// `none` (they contact the business). A queued booking reads
    /// `anyTickets`.
    public var buyerCancellation: String = "anyTickets"
    /// The tickets as one printable PDF — `Booking.ticketsPdf`, served to
    /// the viewer's session (``GraphQLClient/download(_:)``).
    public var ticketsPdfURL: URL? = nil

    /// Whether the policy keeps cancelling this confirmed booking with the
    /// business's staff.
    public var cancelsThroughBusiness: Bool { status == "confirmed" && buyerCancellation == "none" }

    /// Most passes one tap adds — the server's bundle limit
    /// (`WALLET_PASS_BUNDLE_LIMIT`).
    static let walletBundleLimit = 10

    /// The Apple Wallet passes the tickets sheet adds in one tap: each of the
    /// viewer's tickets' own pass, as the web's whole-order badge adds them.
    /// Each is a single `.pkpass` — the order's own link answers a
    /// `.pkpasses` bundle, a zip PassKit won't open. Past what one bundle
    /// carries, the ticket on screen alone, as the web adds them one at a
    /// time there. A ticket handed to a friend's account has no pass here.
    public func appleWalletPassURLs(showing ticket: ManagedTicket?) -> [URL] {
        Self.appleWalletPassURLs(tickets, showing: ticket)
    }

    static func appleWalletPassURLs(_ tickets: [ManagedTicket], showing ticket: ManagedTicket?) -> [URL] {
        let all = tickets.compactMap(\.appleWalletURL)
        if all.count <= walletBundleLimit { return all }
        return ticket?.appleWalletURL.map { [$0] } ?? []
    }

    var isUpcoming: Bool { (startAt ?? .distantFuture) > .now }
    var isOver: Bool { (endAt ?? startAt).map { $0.isAtOrBefore(.now) } ?? false }

    /// Write a review (or Update review): someone to review, on the viewer's
    /// own booking, once the session is over — see `canReview`.
    var offersReview: Bool {
        Self.offersReview(sharedWithViewer: isSharedWithViewer, startAt: startAt, endAt: endAt, hasTargets: !reviewTargets.isEmpty)
    }

    /// The review rule on its own: the session over (its end, else its
    /// start, at or before `now`), as the web's.
    static func offersReview(sharedWithViewer: Bool, startAt: Date?, endAt: Date?, hasTargets: Bool, now: Date = .now) -> Bool {
        guard !sharedWithViewer, hasTargets, let ended = endAt ?? startAt else { return false }
        return ended.isAtOrBefore(now)
    }
}

/// The actions on the viewer's own booking — Update (add or give back places),
/// Reschedule, Change spot, the check-in code or tickets, and whether they're
/// coming — shared by the white-label and Go apps.
///
/// The host app keeps one per booking card, adds ``BookingManagementMenuItems``
/// (Update, Reschedule, Change seat) first in its menu and
/// ``BookingReviewMenuItem`` after Invite a guest, before the destructive
/// Cancel, and attaches
/// ``View/bookingManagementSheets(_:)``. `onChanged` tells the app to reread
/// its own copy of the booking once something here changed it.
@MainActor
@Observable
public final class BookingManagementModel {
    public enum Sheet: String, Identifiable, Sendable {
        case update
        case reschedule
        case changeSpot
        case checkIn
        case tickets

        public var id: String { rawValue }
    }

    public private(set) var booking: ManagedBooking?
    /// A read has come back, with the booking or without it.
    public private(set) var loadSettled = false
    public var sheet: Sheet?
    /// The places the viewer booked for others on the same session, each
    /// with its own door code: the check-in stub then says "Check-in codes",
    /// and the code sheet switches between the viewer's and theirs.
    public var guestCodes: [GuestCheckInCode] = []
    /// Whose place this booking is when the viewer opened a guest's booking
    /// from its row: the code sheet names them rather than "you".
    public var guestName: String?
    /// The whole room with the booking's spots lit, opened from the check-in
    /// step (its stub's Spot map, its ⋯): the session page's booked map
    /// presents it.
    public var showsSpotMap = false
    /// The ticket the tickets sheet opens on, when a ticket stub opened it;
    /// read once as the sheet appears.
    var openingTicketId: ID?
    /// The review sheet, over the session's page.
    public var review: ReviewSheetModel?
    public private(set) var attendancePending = false
    /// Update booking's staged change, kept when the sheet is dismissed so
    /// reopening it finds the same rows — as the web's sheet keeps them —
    /// and let go once the change is saved.
    var updateDraft: UpdateBookingDraft?
    /// Update booking was opened to bring someone: it stages one new place as
    /// it opens, unless something is already staged. Read once by the sheet.
    var addsGuestOnOpen = false

    let host: VerticalsHost
    public let bookingId: ID
    private let onChanged: @MainActor () -> Void

    public init(host: VerticalsHost, bookingId: ID, onChanged: @escaping @MainActor () -> Void = {}) {
        self.host = host
        self.bookingId = bookingId
        self.onChanged = onChanged
        // The card's actions as they were last time, so its menu is whole
        // from the first frame; `load` refreshes them.
        if let booking = host.client.cached(BookingManagementQuery(variables: .init(booking: bookingId)))?.me?.booking {
            self.booking = ManagedBooking(booking)
        }
    }

    public func load() async {
        // Settled either way, so a view holding a place for the booking
        // (the confirmation's ticket stubs) stops waiting on a read that failed.
        defer { loadSettled = true }
        do {
            let data = try await host.client.run(BookingManagementQuery(variables: .init(booking: bookingId)))
            guard let booking = data.me?.booking else { return }
            self.booking = ManagedBooking(booking)
        } catch {
            // The card still works without these actions; it shows what it has.
        }
    }

    /// After a change: reread here and tell the app.
    func changed(_ message: String?) async {
        // The booking moved on: a staged change was staged against the old one.
        updateDraft = nil
        if let message { BookingToast.done(message) }
        await load()
        onChanged()
    }

    // MARK: What the card offers

    private var isActive: Bool {
        guard let booking else { return false }
        return ["confirmed", "waitlisted"].contains(booking.status) && !booking.isSharedWithViewer
    }

    /// Update: a booked or queued party that hasn't started, with places to
    /// give back or room to grow. An offered party accepts its offer first.
    public var canUpdate: Bool {
        guard isActive, let booking, booking.isUpcoming else { return false }
        return booking.reschedulableUntil == nil
    }

    /// Invite a guest is Bring a guest reached from the booking card: it
    /// joins this booking — Update booking, opened holding one new place —
    /// while the booking can still change and the session has room for
    /// them. Sold out, the guest's own booking (the waitlist) is the app's
    /// to start. The web's `addGuestSheet`.
    public func invitesGuestIntoBooking(sessionAvailability: String?) -> Bool {
        Self.invitesGuestIntoBooking(canUpdate: canUpdate, sessionAvailability: sessionAvailability)
    }

    nonisolated static func invitesGuestIntoBooking(canUpdate: Bool, sessionAvailability: String?) -> Bool {
        canUpdate && sessionAvailability != "soldOut"
    }

    /// Invite a guest: opens Update booking holding one new place when the
    /// booking can still change and the session takes another guest
    /// (`UpdateBookingDraft.takesGuest` — not a class each buyer books for
    /// themselves, and with room left), and says so; false leaves the guest
    /// to book on their own. The session is read first, and kept for the sheet.
    public func inviteGuest(sessionAvailability: String?) async -> Bool {
        guard invitesGuestIntoBooking(sessionAvailability: sessionAvailability),
              let draft = preparedUpdateDraft() else { return false }
        if draft.needsLoad {
            draft.needsLoad = false
            await draft.session.load()
        }
        guard draft.takesGuest else { return false }
        // The sheet opens on the session just read rather than reading it again.
        openUpdate(addingGuest: true)
        return true
    }

    /// Opens Update booking. `addingGuest` stages one new place as it opens —
    /// Invite a guest, and Get more tickets — the web's `addOnOpen`.
    public func openUpdate(addingGuest: Bool = false) {
        // Made before the sheet is, so its first frame draws from the
        // client's kept answers rather than a skeleton.
        _ = preparedUpdateDraft()
        addsGuestOnOpen = addingGuest
        sheet = .update
    }

    /// The staged change Update booking opens on: the one a dismissed sheet
    /// kept, else a new one. A new one opens on the session as the client
    /// last read it — the booked page's own reads of the session and its
    /// room — and is read fresh by the sheet (`needsLoad`).
    func preparedUpdateDraft() -> UpdateBookingDraft? {
        guard let sessionId = booking?.sessionId else { return nil }
        if let kept = updateDraft, kept.session.sessionId == sessionId { return kept }
        let draft = UpdateBookingDraft(manager: self, sessionId: sessionId)
        updateDraft = draft
        return draft
    }

    /// An appointment or rental that can still be moved.
    public var canReschedule: Bool {
        guard isActive, let booking, booking.status == "confirmed",
              let until = booking.reschedulableUntil else { return false }
        return until > .now
    }

    /// One spot, on a map the session still lets people move around on.
    public var canChangeSpot: Bool {
        guard isActive, let booking, booking.status == "confirmed",
              booking.spotId != nil, booking.admissions == 1,
              let until = booking.spotChangesUntil else { return false }
        return until > .now
    }

    /// What the viewer shows at the door. A ticket order scans each ticket on
    /// its own, so it shows its tickets instead of one code.
    public var doorAction: Sheet? {
        guard let booking, booking.status == "confirmed", !booking.isOver,
              booking.businessHandle != nil else { return nil }
        // A seat's row makes a performance's place a ticket; a class's spot
        // in a row is still one place checked in with its code, as the web's.
        let ticketed = booking.tickets.count > 1
            || booking.tickets.contains { $0.typeName != nil || (booking.isPerformance && $0.rowLabel != nil) }
        return ticketed ? .tickets : .checkIn
    }

    /// "Are you still coming?", when the activity's reminders ask it.
    public var showsAttendance: Bool {
        guard let booking, booking.status == "confirmed", !booking.checkedIn,
              !booking.isSharedWithViewer, booking.isUpcoming else { return false }
        return booking.asksToConfirm
    }

    // MARK: Reviews

    /// Write or update a review of the business or whoever led the session,
    /// once the viewer has been — the web booking page's review action. Only
    /// once the session is over (its end, else its start, has passed), as the
    /// web's: the server lets a buyer with any booking at the business review
    /// it, but nobody reviews a night three days away.
    public var canReview: Bool {
        booking?.offersReview ?? false
    }

    /// "Update review" when every target already has the viewer's review.
    public var reviewActionLabel: String {
        let targets = booking?.reviewTargets ?? []
        let reviewed = !targets.isEmpty && targets.allSatisfy { $0.existingReview != nil }
        return L10n.string(forKey: reviewed ? "manage.review.update" : "manage.review.write", table: .bookings)
    }

    /// In the fortnight after the session: a target the viewer has not
    /// reviewed — the prompt on the booking card asks for it. Later, the
    /// menu's Write a review still offers it.
    public var promptsReview: Bool {
        guard let booking, booking.isOver, booking.status == "confirmed", !booking.isSharedWithViewer,
              let ended = booking.endAt ?? booking.startAt,
              Date.now.timeIntervalSince(ended) < 14 * 24 * 60 * 60 else { return false }
        return booking.reviewTargets.contains { $0.existingReview == nil }
    }

    /// Who the prompt asks about: the first target still unreviewed — the
    /// one the sheet opens on.
    var promptTarget: ReviewTarget? {
        booking?.reviewTargets.first { $0.existingReview == nil }
    }

    public func openReview() {
        guard let booking, !booking.reviewTargets.isEmpty else { return }
        // Lead with what is still unreviewed, as the prompt asks for it.
        let targets = booking.reviewTargets.filter { $0.existingReview == nil }
            + booking.reviewTargets.filter { $0.existingReview != nil }
        review = ReviewSheetModel(host: host, targets: targets, sessionId: booking.sessionId)
    }

    func reviewFinished(_ outcome: ReviewOutcome) {
        review = nil
        Task {
            // A delete was already reported by its confirmation.
            await changed(outcome == .deleted ? nil : outcome.toast)
        }
    }

    /// Whether the booking holds places on the session's spot map — a
    /// general-admission night's tickets name no seat.
    public var onSpotMap: Bool {
        guard let booking else { return false }
        return booking.spotId != nil || booking.tickets.contains { $0.spotLabel != nil || $0.rowLabel != nil || $0.seatLabel != nil }
    }

    /// "Spot" or "Seat": a seated show sells seats; a class's spot in a
    /// lettered row is still a spot.
    var spotIsSeat: Bool {
        guard let booking, booking.isPerformance else { return false }
        return booking.tickets.contains { $0.rowLabel != nil }
    }

    // MARK: Attendance

    public func respondToAttendance(coming: Bool) async {
        guard let booking else { return }
        attendancePending = true
        defer { attendancePending = false }
        do {
            let result = try await host.client.run(RespondToBookingAttendanceMutation(variables: .init(
                booking: booking.id,
                response: coming ? "confirmed" : "declined",
                sessionStartAt: booking.startAt.map(DateTime.init)
            ))).respondToBookingAttendance
            if let message = result.errors.combinedMessage {
                BookingToast.failed(message)
                return
            }
            let business = booking.businessName ?? ""
            await changed(String(format: L10n.string(coming ? "attendance.confirmedToast %@" : "attendance.declinedToast %@"), business))
        } catch {
            BookingToast.failed(error.userFacingMessage)
        }
    }

    // MARK: Check-in codes

    /// More than one code to show at the door: the viewer's and a guest's.
    public var hasGuestCodes: Bool { !guestCodes.isEmpty }

    /// A guest booking's door code — the same URL as the viewer's own, on
    /// that booking's id.
    func checkInURL(guest: GuestCheckInCode) -> URL? {
        guard let handle = booking?.businessHandle else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.businessHost(for: host.webOrigin)
        components.path = "/@\(handle)/check-in/\(Self.rawId(guest.bookingId))"
        return components.url
    }

    /// `https://business.<root>/@<handle>/check-in/<booking>[/<ticket>]` — what
    /// the door scanner and the phone camera both read (`buildCheckInUrl`).
    func checkInURL(ticket: ManagedTicket? = nil) -> URL? {
        guard let booking, let handle = booking.businessHandle else { return nil }
        var path = "/@\(handle)/check-in/"
        if booking.isSharedWithViewer, let ticket {
            // A shared ticket shows its own code, which names no booking.
            path += "ticket/\(Self.rawId(ticket.id))"
        } else {
            path += Self.rawId(booking.id)
            if let ticket { path += "/\(Self.rawId(ticket.id))" }
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.businessHost(for: host.webOrigin)
        components.path = path
        return components.url
    }

    /// The uuid at the end of a `gid://Sessions/<Type>/<uuid>`.
    static func rawId(_ id: ID) -> String {
        guard id.rawValue.hasPrefix("gid://"), let slash = id.rawValue.lastIndex(of: "/") else { return id.rawValue }
        return String(id.rawValue[id.rawValue.index(after: slash)...])
    }

    /// `go.sessions.website` → `business.sessions.website`: the staff host,
    /// where the scanner landing page lives.
    static func businessHost(for origin: URL) -> String {
        var labels = (origin.host ?? "sessions.website").split(separator: ".").map(String.init)
        if labels.count > 2 { labels.removeFirst() }
        return (["business"] + labels).joined(separator: ".")
    }
}

extension ManagedBooking {
    init(_ data: BookingManagementQuery.Data.Booking) {
        let bookerId = data.participant?.id
        id = data.id
        status = data.status
        admissions = data.admissions
        checkedIn = data.checkedInAt != nil
        attendanceResponse = data.attendanceResponse
        buyerCancellation = data.buyerCancellation ?? "anyTickets"
        reschedulableUntil = data.reschedulableUntil?.date
        isSharedWithViewer = data.receivedShare != nil
        spotId = data.spot?.id
        spotLabel = data.spot?.label
        bookerParticipantId = bookerId
        bookerName = data.participant?.name
        appleWalletURL = data.walletPass?.apple.flatMap(URL.init(string:))
        googleWalletURL = data.walletPass?.google.flatMap(URL.init(string:))
        ticketsAppleWalletURL = data.ticketsWalletPass?.apple.flatMap(URL.init(string:))
        ticketsGoogleWalletURL = data.ticketsWalletPass?.google.flatMap(URL.init(string:))
        ticketsPdfURL = data.ticketsPdf.flatMap(URL.init(string:))
        tickets = data.tickets.enumerated().map { index, ticket in
            ManagedTicket(
                id: ticket.id,
                number: index + 1,
                participantId: ticket.participant?.id,
                participantName: ticket.participant?.name,
                avatarURL: ticket.participant?.avatar?.url.flatMap(URL.init(string:)),
                avatarThumbHash: ticket.participant?.avatar?.thumbhash,
                typeName: ticket.price?.name,
                spotLabel: ticket.spot?.label,
                rowLabel: ticket.spot?.rowLabel,
                seatLabel: ticket.spot?.spotLabel,
                checkedIn: ticket.checkedInAt != nil,
                shareURL: ticket.share.flatMap { URL(string: $0.url) },
                shareExpiresAt: ticket.share?.expiresAt.date,
                appleWalletURL: ticket.walletPass?.apple.flatMap(URL.init(string:)),
                googleWalletURL: ticket.walletPass?.google.flatMap(URL.init(string:)),
                priceId: ticket.price?.id,
                quantityStep: max(1, ticket.price?.quantityStep ?? 1),
                spotId: ticket.spot?.id
            )
        }
        sessionId = data.session?.id
        sessionName = data.session?.name ?? data.session?.activity?.name ?? ""
        startAt = data.session?.startAt?.date
        endAt = data.session?.endAt?.date
        spotChangesUntil = data.session?.spotChangesUntil?.date
        asksToConfirm = data.session?.activity?.reminders.contains { $0.askToConfirm } ?? false
        isPerformance = BusinessVocabulary.activityIsPerformance(type: data.session?.activity?.type)
        businessHandle = data.session?.activity?.business.handle
        businessName = data.session?.activity?.business.name
        businessIconURL = data.session?.activity?.business.brand?.icon?.url.flatMap(URL.init(string:))
        businessIconThumbHash = data.session?.activity?.business.brand?.icon?.thumbhash
        let localization = data.session?.activity?.business.localization
        currency = localization?.currency ?? "CAD"
        // The device's own zone, as every session time reads (#4086).
        timeZone = .autoupdatingCurrent
        var targets: [ReviewTarget] = []
        if let business = data.session?.activity?.business, business.viewerCanReview || business.viewerReview != nil {
            targets.append(ReviewTarget(
                kind: .business,
                id: business.id,
                name: business.name,
                imageURL: business.brand?.icon?.url.flatMap(URL.init(string:)),
                imageThumbhash: business.brand?.icon?.thumbhash,
                existingReview: business.viewerReview?.existing
            ))
        }
        for member in (data.session?.staff ?? []).compactMap(\.staffMember)
        where (member.viewerCanReview || member.viewerReview != nil) && !targets.contains(where: { $0.id == member.id }) {
            targets.append(ReviewTarget(
                kind: .staff,
                id: member.id,
                name: member.name.full,
                imageURL: member.profileImage?.url.flatMap(URL.init(string:)),
                imageThumbhash: member.profileImage?.thumbhash,
                businessName: data.session?.activity?.business.name,
                existingReview: member.viewerReview?.existing
            ))
        }
        reviewTargets = targets
    }
}

enum PeopleCount {
    /// "1 person" / "3 people".
    static func string(_ count: Int) -> String {
        L10n.string("manage.people \(count)")
    }
}

/// A guest's own booking on the session, as the check-in code sheet pages to
/// it: who (their name, or "Guest 1") and their spot.
public struct GuestCheckInCode: Sendable, Hashable, Identifiable {
    public let bookingId: ID
    public let name: String
    /// False for a ticket guest never named, counted rather than named.
    public let isNamed: Bool
    public let spotLabel: String?

    public var id: ID { bookingId }

    public init(bookingId: ID, name: String, isNamed: Bool, spotLabel: String?) {
        self.bookingId = bookingId
        self.name = name
        self.isNamed = isNamed
        self.spotLabel = spotLabel
    }
}
