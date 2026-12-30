import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SwiftUI

// MARK: - Booking one session

public struct SeatSection: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    /// Assigned seating: the buyer picks a seat. Otherwise a general-admission pool.
    public let assigned: Bool
    public let priceCents: Int?
    public let priceLabel: String?
    public let available: Int
    public let total: Int
}

public struct SeatMapStage: Sendable, Hashable {
    public let isScreen: Bool
    public let label: String?
    public let x: Double
    public let y: Double
    public let width: Double
    public let depth: Double
    /// Clockwise degrees; at 0 the stage faces down the map (+y).
    public var rotation: Double = 0
    public var form: Form = .end
    /// Its mark (`SpotMapStageIcon`: "instructor", "screen", …), or nil.
    public var icon: String? = nil
    /// `text`, `icon` or `both`: the name, the mark, or the mark over the name.
    public var labelDisplay: String = "text"

    /// The mark drawn in place of the name, when the stage shows one.
    public var mark: SpotIconDrawing? { SpotMapStageShape.mark(icon: icon, labelDisplay: labelDisplay) }

    /// Where the audience sits: facing one end, all the way round, or in two
    /// banks either side.
    public enum Form: String, Sendable, Hashable {
        case end
        case inTheRound
        case traverse
    }
}

/// Where a booking's seat map stands: its seats on the way, drawn, or failed
/// with a way to try again.
public enum SeatsLoad: Equatable, Sendable {
    case loading
    case loaded
    case failed
}

/// How full a session is, as `Session.availability` reports it.
public enum SessionAvailability: String, Sendable {
    case open
    case fewLeft
    case lastSpot
    case soldOut
}

/// Who a session lets a buyer book for (`registration.participants.mode`).
public enum ParticipantsMode: String, Sendable {
    case selfOnly
    case guestOnly
    case both
}

/// A child the viewer manages, with whether the session's age rule admits them.
public struct FamilyMember: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let age: Int?
    public let eligible: Bool

    /// An unknown age is let through, as on the web; the server still checks.
    static func eligible(age: Int?, minimumAge: Int?, maximumAge: Int?) -> Bool {
        guard let age else { return true }
        if let minimumAge, age < minimumAge { return false }
        if let maximumAge, age > maximumAge { return false }
        return true
    }
}

/// Who the booking is for.
public enum Attendee: Hashable, Sendable {
    case myself
    case familyMember(ID)
    case guest
}

/// Who runs a session, as its checkout summary shows them: their name, and a
/// small photo beside it.
public struct BookingInstructor: Sendable, Equatable {
    public let name: String
    public let imageURL: URL?
}

/// A session page's pinned action, as the web's session sheet words it.
public enum SessionPageAction {
    /// "Get tickets" for a performance that sells ticket types (the web
    /// sheet's `sellsTickets && saysTickets`); nil for every other session,
    /// which the app's own "Book" names.
    public static func ticketsLabel(sellsTickets: Bool, saysTickets: Bool) -> String? {
        sellsTickets && saysTickets ? L10n.string("showtimes.getTickets") : nil
    }
}

/// A membership the buyer holds here that would pay for a session but is on
/// hold on its day: shown in the payment list, never chosen.
public struct HeldBookingMembership: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    /// Nil only for an answer that left it out; read as on hold, no dates.
    public let hold: EntitlementHoldPeriod?

    /// Why it can't be chosen, as the web says it: "On hold until Dec 19",
    /// "On hold from Dec 10 to Dec 19" for a hold still to come, or "On hold"
    /// with no end date — its days in the business's time zone, the last day
    /// on hold rather than the exclusive end.
    public func holdLine(timeZone: TimeZone, now: Date = .now) -> String {
        guard let hold else { return L10n.string("purchases.onHold") }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = timeZone
        // Purchases' own wording, with its days in the business's zone.
        return PurchaseDates.holdLine(hold, now: now) { $0.formatted(style) }
    }
}

public struct BookableSession: Sendable {
    public let id: ID
    public let title: String
    public let description: String?
    public let posterURL: URL?
    /// A performance: the "Your booking" card leads with its poster. Any
    /// other activity leads with who runs it, never its photo.
    public let isPerformance: Bool
    /// The booked confirmation's hero: the activity's wide cover at full
    /// width, else its poster. Host-relative.
    public let heroImageURL: URL?
    /// The `sessions.trailer` link, as a tile.
    public let trailer: VideoLink?
    /// Who performs on this date; nil when nothing is billed.
    public let lineup: Lineup?
    public let startAt: Date
    public let endAt: Date?
    /// A one-off's own date line (`EventDateLine`); nil keeps the long form.
    public let eventDateLine: String?
    /// When it is: a one-off's event line, else the long date.
    public var whenLine: String {
        eventDateLine ?? "\(startAt.formatted(SessionsDateFormat.style().weekday(.wide).month(.wide).day())) · \(SessionsDateFormat.time(startAt))"
    }
    public let locationName: String?
    /// The street address and where it is, for the booked check-in step.
    public let locationAddress: String?
    public let locationLatitude: Double?
    public let locationLongitude: Double?
    /// Who runs it — the first named staff member — for the checkout summary.
    public let instructor: BookingInstructor?
    /// Everyone who runs it, in order: the booking summary card's photos.
    public let staff: [BookingInstructor]
    /// The business's own mark, on the corner of the summary card's photo.
    public let businessIconURL: URL?
    /// The signed-in viewer's photo: their party row and the booked card.
    public let viewerAvatarURL: URL?
    /// Their name, for the initials when they have no photo.
    public let viewerName: String?
    /// The business's own clock, which "Today" and "Tomorrow" are read on,
    /// and the booked confirmation's timeline is dated in.
    public let timeZone: TimeZone
    /// Until when cancelling is free; nil when the policy has no window.
    public let freeCancellationUntil: Date?
    /// The business is in test mode and this booking goes away
    /// (`testRecordClearing`): the confirmation says it is a test, since a
    /// free booking had no checkout to say so.
    public private(set) var testBooking: TestBookingFate? = nil
    /// The viewer's booking's confirmation code, when they hold one.
    public let myConfirmationCode: String?
    public let businessId: ID
    public let businessName: String
    /// `/@handle`: where the Lock Screen's booking opens the session again.
    public let businessHandle: String?
    /// Whether a signed-out buyer can book as a guest.
    public let guestCheckout: GuestCheckoutPolicy
    /// The code pills checkout offers: a kind only when the business has it.
    let offeredCodes: [CheckoutCodeKind]
    let stripePublishableKey: String?
    public let price: Int
    /// The session costs nothing to book: its payment resolution is free,
    /// with no way to pay to choose between (a paid one always offers the
    /// card). Read from the session, not the basket, so it holds steady
    /// while tickets and seats are picked. The web's `isFreeSession`.
    public let isFree: Bool
    public let availability: SessionAvailability?
    public let soldOut: Bool
    public let registrationOpen: Bool
    public let individualsAllowed: Bool
    public let participantsMode: ParticipantsMode
    /// What checkout asks for each guest the buyer brings.
    public let guestDetails: GuestDetailsRequirement
    public let waitlistEnabled: Bool
    /// Promotion books a place outright rather than offering it.
    public let waitlistAutomatic: Bool
    /// Positions are hidden when the business hides waitlist counts.
    public let showsWaitlistPosition: Bool
    public let familyMembers: [FamilyMember]
    public let calendarURL: URL?
    public let googleCalendarURL: URL?
    /// The viewer's own booking status: `confirmed`, `waitlisted` or `offered`.
    public let myBookingStatus: String?
    public let myWaitlistPosition: Int?
    public let acceptsTips: Bool
    /// Whether checkout asks for an optional donation to the business.
    public let acceptsDonations: Bool
    /// What the business says about donations, as Markdown in the viewer's
    /// language; nil when it says nothing (checkout then names the business).
    public let donationMessage: String?
    /// The ticket types on sale — the ones a buyer can pick. A seated show
    /// leaves group rates (sold in sets) out.
    public let ticketTypes: [TicketType]
    /// Every type the picker lists: `ticketTypes`, plus the sold-out or
    /// ended ones the business keeps showing (`closed` set), in its order.
    public let ticketRows: [TicketType]
    /// The types one more place can be added at, a ticket at a time: on sale
    /// and not sold in sets. A group rate is added a whole set at a time,
    /// which "Add places" doesn't do, as on the web.
    public var placeTicketTypes: [TicketType] { ticketTypes.filter { !$0.soldInSets } }
    public let remainingCapacity: Int?
    /// The most tickets this order may take across every type, or nil: the
    /// activity's per-order limit, or — on a high-demand on-sale, where that
    /// limit counts every order the buyer has placed — what they may still
    /// add (`viewerTicketsRemaining`), whichever is smaller.
    public let maxTicketsPerOrder: Int?
    /// A sellout on-sale (`registration.highDemand`): buyers wait their turn
    /// in the session's waiting room before they can pick or pay.
    public let highDemand: Bool
    public let creditOptions: [BookingCreditOption]
    /// The buyer's memberships here that would pay for this session but are
    /// on hold on its day (`PaymentResolution.heldMemberships`), which
    /// `creditOptions` leaves out: the payment list keeps them in their place
    /// as rows that can't be chosen, saying why.
    public let heldMemberships: [HeldBookingMembership]
    /// The gift card the buyer holds here whose balance covers a place
    /// (`GiftCardPaymentOption`), as the server lists it: after the passes
    /// and memberships, before buying a pass. Paid with by its code.
    public let giftCardOption: HeldGiftCard?
    /// The business collects payment later (`paymentCollection: manual`):
    /// nothing moves at booking, so no gift card is offered.
    public let defersPayment: Bool
    /// Passes the buyer can buy here and book with (`BuyPassPaymentOption`),
    /// intro offers first; empty when the server offers none.
    public let buyablePasses: [BuyablePass]
    public let mapName: String?
    public let stage: SeatMapStage?
    /// The room around the spots the picker draws: the street outside,
    /// walls, the way in.
    public let markings: [SpotMapMarking]
    public let sections: [SeatSection]
    /// Each block's drawing ("seat", "bike", …) and the room it gives a spot,
    /// by bare block id, so a seat is drawn as the web map draws it.
    let spotBlocks: [String: SeatBlock]
    public let bookedAdmissions: Int?
    public let bookedSeat: String?
    /// The viewer's own held spot (bare id), so a guest's booked map still
    /// shows where the viewer sits beside them.
    public let bookedSeatId: String?
    let blocks: [RegistrationBlockData]
    let viewerHeldSpotIds: [ID]
    /// When the seats this buyer's key holds lapse.
    let viewerHoldExpiresAt: Date?
    /// How long the map holds a picked seat.
    let seatHoldSeconds: Int
    /// Capped general admission: Continue holds the places before checkout,
    /// so the buyer who loses the race for the last ones hears it first.
    public let holdsPlaces: Bool
    /// The door age rule (the age requirement's `checkedAtDoor`): a chip among the facts,
    /// and at a minimum age, a checkbox the checkout needs ticked.
    public let admissionAge: AdmissionAge

    /// The viewer already holds a place of their own on this session.
    var hasOwnPlace: Bool {
        ["confirmed", "waitlisted", "offered"].contains(myBookingStatus ?? "")
    }

    /// A guest can be booked while registration is open to individuals and the
    /// session isn't self-only — on a full session, only onto its waitlist.
    var canAddGuest: Bool {
        registrationOpen && individualsAllowed && participantsMode != .selfOnly && (!soldOut || waitlistEnabled)
    }

    /// The web's participant rules: a guest-only session books guests; once
    /// the viewer has a place, a `both` session books a guest; family members
    /// can always be picked (an ineligible one is shown but blocks booking).
    /// A ticket order buys a party of admissions, not one attendee's place,
    /// so it has no "myself or a guest" (the web's `participantMode` is
    /// `self` for `sellsChosenPrices`), and holding tickets never turns the
    /// next order into a guest's.
    var attendeeOptions: [Attendee] {
        let family = familyMembers.map { Attendee.familyMember($0.id) }
        switch participantsMode {
        case .guestOnly:
            return canAddGuest ? [.guest] : []
        case .selfOnly:
            return (hasOwnPlace ? [] : [.myself]) + family
        case .both where sellsTickets:
            return [.myself] + family
        case .both:
            let guest: [Attendee] = canAddGuest ? [.guest] : []
            return hasOwnPlace ? guest + family : [.myself] + family + guest
        }
    }

    /// A full session with a waitlist takes waitlist joins instead of
    /// bookings, except for an offer, which is accepted, and for the viewer's
    /// own second place, which is a guest.
    ///
    /// `soldOutAtPay`: Pay just found the session sold out, whatever this
    /// copy of it says — taken from the refusal rather than a fresh read,
    /// which would rewrite the checkout under the buyer.
    func joinsWaitlist(for attendee: Attendee, soldOutAtPay: Bool = false) -> Bool {
        guard soldOut || soldOutAtPay, waitlistEnabled else { return false }
        if myBookingStatus == "offered" { return false }
        if myBookingStatus == "waitlisted", attendee != .guest { return false }
        return true
    }

    /// The "Your booking" sheet's one line of what is being booked, since the
    /// session's own details stay on the screen beneath it: "Friday,
    /// November 6 · 5:30–6:15 PM · Wheels Room".
    public var bookingSubheading: String {
        // A one-off's own date line, as its session sheet prints it.
        if let eventDateLine {
            return [eventDateLine, locationName?.nilIfBlank].compactMap { $0 }.joined(separator: " · ")
        }
        return Self.bookingSubheading(startAt: startAt, endAt: endAt, locationName: locationName)
    }

    /// What a booking step books, on one line under its heading: "Wheels ·
    /// Saturday, November 7 · 9:30–10:15 AM · Wheels Room".
    public var bookingWhat: String {
        [title.nilIfBlank, bookingSubheading.nilIfBlank].compactMap { $0 }.joined(separator: " · ")
    }

    /// When it is, the short way, as the checkout summary says it: "Today,
    /// 6:30–7:20 PM", "Tomorrow, 12:00–12:50 PM", "Friday, 9:00 AM" within
    /// the week, "Thu, Dec 3, 9:00 AM" beyond — the web's
    /// `formatSessionRelativeWhen`.
    public func relativeWhen(now: Date = .now, locale: Locale = SessionsDateFormat.locale) -> String {
        Self.relativeWhen(startAt: startAt, endAt: endAt, timeZone: timeZone, now: now, locale: locale)
    }

    static func relativeWhen(
        startAt: Date,
        endAt: Date?,
        timeZone: TimeZone,
        now: Date = .now,
        locale: Locale = SessionsDateFormat.locale
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: startAt)).day ?? 0
        let day: String
        if days == 0 || days == 1 {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.unitsStyle = .full
            formatter.formattingContext = .beginningOfSentence
            day = formatter.localizedString(from: DateComponents(day: days))
        } else if days > 1, days < 7 {
            day = startAt.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide))
        } else {
            day = startAt.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.abbreviated).month(.abbreviated).day())
        }
        // Across midnight, each end's own time: an interval style adds the
        // dates when the day changes ("2026-12-11 23:00 – 2026-12-12 00:40").
        let time = SessionFact.timeRange(start: startAt, end: endAt, timeZone: timeZone, locale: locale)
        return "\(day), \(time)"
    }

    static func bookingSubheading(
        startAt: Date,
        endAt: Date?,
        locationName: String?,
        locale: Locale = SessionsDateFormat.locale,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let day = Date.FormatStyle(locale: locale, timeZone: timeZone).weekday(.wide).month(.wide).day()
        // A late show that ends after midnight reads "23:00 – 00:40", never
        // the dates an interval style adds when the day changes.
        let time = SessionFact.timeRange(start: startAt, end: endAt, timeZone: timeZone, locale: locale)
        return [startAt.formatted(day), time, locationName?.nilIfBlank]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// "Full Body TREMBLE · Sat, Dec 19 · 9:30 AM": what is being booked, the
    /// day the short way and the start, on one line — the payment sheet's
    /// subheading, and the booking sheet's bar once its summary card has
    /// scrolled away (the web's `bookingOneLine`). An event over several
    /// days says its dates instead.
    static func bookingOneLine(
        title: String,
        startAt: Date,
        eventDateLine: String? = nil,
        locale: Locale = SessionsDateFormat.locale,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let when = bookingWhen(startAt: startAt, eventDateLine: eventDateLine, locale: locale, timeZone: timeZone)
        return [title.nilIfBlank, when]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The one line's when, without the class: "Sat, Dec 19 · 9:30 AM",
    /// "sam. 19 déc. · 9 h 30" — the day the short way and the start, in the
    /// app's language as the card above says them (``SessionsDateFormat``).
    /// A bar that has to shorten the line shortens the class, never this.
    static func bookingWhen(
        startAt: Date,
        eventDateLine: String? = nil,
        locale: Locale = SessionsDateFormat.locale,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        if let eventDateLine = eventDateLine?.nilIfBlank { return eventDateLine }
        return [
            SessionsDateFormat.shortDay(startAt, timeZone: timeZone, locale: locale),
            SessionsDateFormat.time(startAt, timeZone: timeZone, locale: locale),
        ].joined(separator: " · ")
    }

    /// This session's one line (``bookingOneLine(title:startAt:eventDateLine:locale:timeZone:)``).
    public var bookingOneLine: String {
        Self.bookingOneLine(title: title, startAt: startAt, eventDateLine: eventDateLine, timeZone: timeZone)
    }

    /// This session's when, for the one line (``bookingWhen(startAt:eventDateLine:locale:timeZone:)``).
    public var bookingWhen: String {
        Self.bookingWhen(startAt: startAt, eventDateLine: eventDateLine, timeZone: timeZone)
    }

    /// Sells ticket types or seats (a showtime), rather than one admission.
    public var isTicketed: Bool { !ticketTypes.isEmpty || !sections.isEmpty }

    /// Whether its places are counted as tickets — "2 tickets", a
    /// "Tickets" heading, "Choose seats" — or in the generic words a class
    /// uses ("2 spots", "Prices", "Choose spots"): only a performance that
    /// sells ticket types or seats says tickets (``saysTickets``).
    public var saysTicketsForPlaces: Bool { isTicketed && saysTickets }

    /// A count of this session's places: "2 tickets" on a performance,
    /// "2 spots" on a class.
    public func placeCountLabel(_ count: Int) -> String {
        Self.placeCountLabel(count, saysTickets: saysTicketsForPlaces)
    }

    static func placeCountLabel(_ count: Int, saysTickets: Bool) -> String {
        saysTickets ? L10n.string("showtimes.tickets \(count)") : L10n.string("placeHold.spots \(count)")
    }

    /// The price list's heading: "Tickets" on a performance, "Prices" on a
    /// class selling Member and Drop-in.
    static func pricesHeading(saysTickets: Bool) -> String {
        saysTickets ? L10n.string("showtimes.ticketsHeading") : L10n.string("showtimes.pricesHeading")
    }

    /// The seat step's heading — "Choose seats" in a theatre, "Choose spots"
    /// in a studio — for several places (`many`) or one.
    static func chooseSeatsHeading(many: Bool, saysTickets: Bool) -> String {
        switch (many, saysTickets) {
        case (true, true): L10n.string("showtimes.chooseSeats")
        case (true, false): L10n.string("showtimes.chooseSpots")
        case (false, true): L10n.string("showtimes.chooseSeat")
        case (false, false): L10n.string("showtimes.chooseSpot")
        }
    }

    /// Sells a buyer-picked ticket type (`selection: chosen`, on sale) from
    /// its price list — the session's own, else its activity's. The web
    /// sheet's `sellsTickets` (`admissions.sellsChosenPrices`): the pinned
    /// action then says "Get tickets". Seats alone don't count.
    public var sellsTickets: Bool { !ticketTypes.isEmpty }

    /// Whether the booking is *called* getting tickets — the web sheet's
    /// `saysTickets`. Only a performance's vocabulary sells tickets: a spin
    /// studio selling Member and Drop-in prices still books a class. Copy
    /// only; what the button does stays on ``sellsTickets``.
    public let saysTickets: Bool

    /// A free booking made on "Your booking" says "Get tickets" only for a
    /// performance that sells ticket types (``SessionPageAction/ticketsLabel(sellsTickets:saysTickets:)``,
    /// the web sheet's `sellsChosenPrices && saysTickets`); a free class with
    /// Member and Drop-in prices still says "Book".
    public var freeBookingSaysGetTickets: Bool { isFree && sellsTickets && saysTickets }

    /// The pinned bar's button before checkout: the waiting room's and the
    /// waitlist's own words first, then "Continue" — tickets or a place, as
    /// the web sheet's `continueToCheckout`. "Get tickets" is the session
    /// page's button that opened this sheet, not this one's.
    static func primaryActionLabel(inWaitingRoom: Bool, joinsWaitlist: Bool) -> String {
        if inWaitingRoom { return L10n.string("waitingRoom.action") }
        if joinsWaitlist { return L10n.string("session.waitlist.join") }
        return L10n.string("booking.continue")
    }

    /// A seat must be held before paying when any section assigns seats.
    public var requiresSeat: Bool { sections.contains(where: \.assigned) }

    /// Every ticket needs a seat of its own when no general-admission pool
    /// sits beside the seats: there is nowhere else for it to stand, and
    /// checkout refuses an order with fewer seats than tickets.
    public var seatsEveryTicket: Bool { requiresSeat && sections.allSatisfy(\.assigned) }

    /// The web opens a map section-first only when it has several sections and
    /// either more than 200 seats or a general-admission pool; otherwise the
    /// whole house is drawn at once.
    public var opensSectionFirst: Bool { Self.opensSectionFirst(sections) }

    static func opensSectionFirst(_ sections: [SeatSection]) -> Bool {
        sections.count > 1 && (sections.reduce(0) { $0 + $1.total } > 200 || sections.contains { !$0.assigned })
    }

    init?(
        data: SessionBookingQuery.SessionData,
        me: SessionBookingQuery.Data.Me? = nil,
        botChallengeSiteKey: String? = nil
    ) {
        guard let activity = data.activity else { return nil }
        id = data.id
        // The session's own name ("Weekend Reformer"), else its activity's.
        title = data.name?.nilIfBlank ?? activity.name
        description = activity.description?.nilIfBlank
        saysTickets = BusinessVocabulary.activitySaysTickets(type: activity.type)
        posterURL = (activity.posterImage ?? activity.coverImage)?.url.flatMap(URL.init(string:))
        isPerformance = BusinessVocabulary.activityIsPerformance(type: activity.type)
        heroImageURL = (activity.heroImage?.url ?? activity.posterImage?.url).flatMap(URL.init(string:))
        trailer = VideoLink.trailer(in: (data.metadata ?? []).map { (name: $0.name, values: $0.values) })
        lineup = data.lineup.flatMap { $0.sets.isEmpty ? nil : $0 }
        startAt = data.startAt.date
        endAt = data.endAt?.date
        eventDateLine = EventDateLine.forOneOff(
            activityType: data.activity?.type,
            showtimeCount: data.activity?.showtimeCount,
            start: data.startAt.date,
            end: data.endAt?.date
        )
        locationName = data.location?.name
        locationAddress = data.location?.address?.nilIfBlank
        locationLatitude = data.location?.latitude
        locationLongitude = data.location?.longitude
        staff = (data.staff ?? []).compactMap { assignment -> BookingInstructor? in
            guard let member = assignment.staffMember, let name = member.name?.full?.nilIfBlank else { return nil }
            return BookingInstructor(name: name, imageURL: member.profileImage?.url.flatMap(URL.init(string:)))
        }
        instructor = staff.first
        businessIconURL = activity.business.brand?.icon?.url.flatMap(URL.init(string:))
        viewerAvatarURL = me?.user?.avatar?.url.flatMap(URL.init(string:))
        viewerName = me?.user?.name?.full?.nilIfBlank
        // The device's own zone, as every session time reads (#4086).
        timeZone = .autoupdatingCurrent
        freeCancellationUntil = data.freeCancellationUntil?.date
        testBooking = TestBookingFate(testRecordClearing: activity.business.stripe?.testRecordClearing)
        myConfirmationCode = data.myBooking?.confirmationCode?.nilIfBlank
        businessId = activity.business.id
        businessName = activity.business.name
        businessHandle = activity.business.handle?.nilIfBlank
        guestCheckout = GuestCheckoutPolicy(enabled: activity.business.guestCheckoutEnabled, siteKey: botChallengeSiteKey)
        offeredCodes = CheckoutCodeKind.offered(
            discounts: activity.business.hasDiscounts ?? true,
            giftCards: activity.business.hasGiftCards ?? true
        )
        stripePublishableKey = activity.stripePublishableKey
        price = data.paymentResolution?.price ?? data.price
        isFree = data.paymentResolution.map { $0.price <= 0 && $0.options.isEmpty } ?? false
        availability = data.availability.flatMap(SessionAvailability.init(rawValue:))
        soldOut = availability == .soldOut
        registrationOpen = data.registration.status == "open"
        individualsAllowed = data.registration.restrictions.individuals.allowed
        participantsMode = ParticipantsMode(rawValue: data.registration.participants.mode) ?? .selfOnly
        guestDetails = data.registration.participants.guestDetails.flatMap(GuestDetailsRequirement.init(rawValue:)) ?? .name
        waitlistEnabled = data.registration.waitlist.enabled
        // An age-ruled place is only ever offered, never booked unasked.
        waitlistAutomatic = data.registration.waitlist.automatic && AdmissionAge(
            minimumAge: data.registration.restrictions.age?.minimumAge,
            checkedAtDoor: data.registration.restrictions.age?.checkedAtDoor
        ).minimumAge == nil
        showsWaitlistPosition = data.registration.waitlist.countVisibility != "hidden"
        let age = data.registration.restrictions.age
        familyMembers = (me?.managedChildren ?? []).map { child in
            FamilyMember(
                id: child.id,
                name: child.user?.name.full ?? "",
                age: child.age,
                eligible: FamilyMember.eligible(age: child.age, minimumAge: age?.minimumAge, maximumAge: age?.maximumAge)
            )
        }
        calendarURL = data.calendar?.url.flatMap(URL.init(string:))
        googleCalendarURL = data.calendar?.googleUrl.flatMap(URL.init(string:))
        // `myBooking` is a held place; a queued or offered one is `myWaitlistBooking`.
        let place = data.myBooking ?? data.myWaitlistBooking
        myBookingStatus = place?.status
        myWaitlistPosition = place?.waitlistPosition
        acceptsTips = data.registration.acceptsTips
        acceptsDonations = data.registration.acceptsDonations ?? false
        donationMessage = data.registration.donationMessage?.nilIfBlank
        // On sale, plus the closed tiers the business keeps listed, in its
        // order (the web's `ChosenPriceSelection`); a tier that hasn't opened
        // yet, or is paused, isn't a row at all.
        let listed = data.prices.compactMap { price -> TicketType? in
            guard price.selection == "chosen" else { return nil }
            var closed: TicketType.Closed?
            if !price.onSale {
                guard price.showWhenClosed == true,
                      let status = price.saleStatus.flatMap(TicketType.Closed.init(rawValue:))
                else { return nil }
                closed = status
            }
            return TicketType(
                id: price.id,
                name: price.name,
                description: price.description?.nilIfBlank,
                unitPrice: price.effectiveAmount ?? price.amount,
                maxPerOrder: price.maxPerOrder,
                available: price.available,
                // A policy this client doesn't know reads as `charged`, as on
                // the web: the server prices the seat either way, and quoting
                // a fee that turns out covered is the safer mistake.
                feeOnEntitlement: (price.feeEntitlementPolicy ?? "covered") == "covered" ? 0 : max(0, price.feeAmount ?? 0),
                quantityStep: max(1, price.quantityStep ?? 1),
                closed: closed,
                feeAmount: max(0, price.feeAmount ?? 0),
                feeName: price.feeName?.nilIfBlank
            )
        }
        remainingCapacity = data.registration.restrictions.individuals.limit.map { max(0, $0 - data.admissionCount) }
        maxTicketsPerOrder = Self.ticketLimit(
            perOrder: data.registration.maxTicketsPerOrder,
            viewerRemaining: data.viewerTicketsRemaining
        )
        highDemand = data.registration.highDemand ?? false
        creditOptions = (data.paymentResolution?.options ?? []).compactMap { option in
            guard option.typename != "GiftCardPaymentOption", let entitlement = option.entitlement else { return nil }
            return BookingCreditOption(
                id: entitlement.id,
                name: option.pass?.name ?? option.membership?.name ?? L10n.string("booking.payment.credit"),
                creditsRemaining: entitlement.creditsRemaining ?? entitlement.guestCreditsRemaining,
                kind: option.typename == "PassPaymentOption" ? .pass : .membership,
                creditCost: option.creditCost ?? 1,
                productId: option.pass?.id ?? option.membership?.id,
                expiresAt: entitlement.expiresAt?.date,
                artURL: (option.pass?.featuredImage ?? option.membership?.featuredImage)?.url.flatMap(URL.init(string:))
            )
        }
        heldMemberships = (data.paymentResolution?.heldMemberships ?? []).compactMap { held in
            guard held.product.typename == "Membership" else { return nil }
            return HeldBookingMembership(
                id: held.id,
                name: held.product.name?.nilIfBlank ?? L10n.string("products.membership"),
                hold: held.hold
            )
        }
        giftCardOption = (data.paymentResolution?.options ?? []).lazy.compactMap { option -> HeldGiftCard? in
            guard option.typename == "GiftCardPaymentOption", let entitlement = option.entitlement,
                  let code = entitlement.giftCardCode?.trimmingCharacters(in: .whitespaces), !code.isEmpty,
                  let balance = entitlement.balanceRemaining, balance > 0
            else { return nil }
            return HeldGiftCard(id: entitlement.id, code: code, balance: balance, createdAt: "")
        }.first
        defersPayment = data.registration.paymentCollection == "manual" && (data.paymentResolution?.price ?? data.price) > 0
        buyablePasses = BuyablePass.offered(in: data.paymentResolution?.options ?? [])
        if let spotMap = data.spotMap {
            mapName = spotMap.map.name
            stage = spotMap.map.stage.map {
                SeatMapStage(
                    isScreen: $0.kind == "screen", label: $0.label?.nilIfBlank, x: $0.x, y: $0.y, width: $0.width, depth: $0.depth,
                    rotation: $0.rotation, form: $0.form.flatMap(SeatMapStage.Form.init(rawValue:)) ?? .end,
                    icon: $0.icon, labelDisplay: $0.labelDisplay ?? "text"
                )
            }
            markings = (spotMap.map.elements ?? []).map {
                SpotMapMarking(kind: $0.kind, label: $0.label, x: $0.x, y: $0.y, width: $0.width, height: $0.height, rotation: $0.rotation)
            }.filter(\.isDrawn)
            spotBlocks = Dictionary(
                (spotMap.map.blocks ?? []).map { (SpotIds.bare($0.id.rawValue), SeatBlock(icon: $0.icon, spotSpacing: $0.spotSpacing, rowSpacing: $0.rowSpacing)) },
                uniquingKeysWith: { first, _ in first }
            )
            let counts = Dictionary(spotMap.sections.map { (SpotIds.bare($0.section.id.rawValue), $0) }, uniquingKeysWith: { a, _ in a })
            sections = spotMap.map.sections.sorted { $0.sortOrder < $1.sortOrder }.map { section in
                let count = counts[SpotIds.bare(section.id.rawValue)]
                return SeatSection(
                    id: section.id,
                    name: section.name,
                    assigned: section.assignment == "assigned",
                    // A free showtime shows no section prices, as on the web.
                    priceCents: data.price == 0 ? nil : (count?.priceCents ?? section.priceCents),
                    priceLabel: section.priceLabel?.nilIfBlank,
                    available: count?.available ?? 0,
                    total: count?.total ?? 0
                )
            }
            viewerHeldSpotIds = spotMap.viewerHeldSpotIds
            viewerHoldExpiresAt = spotMap.viewerHoldExpiresAt?.date
            seatHoldSeconds = spotMap.map.holdSeconds
        } else {
            mapName = nil
            stage = nil
            markings = []
            spotBlocks = [:]
            sections = []
            viewerHeldSpotIds = []
            viewerHoldExpiresAt = nil
            seatHoldSeconds = 600
        }
        // At a seated show + is one seat and its ticket, which a set can't be
        // bought in, so a group rate sits out the seated picker, as on the
        // web.
        let seated = sections.contains(where: \.assigned)
        ticketRows = seated ? listed.filter { !$0.soldInSets } : listed
        ticketTypes = ticketRows.filter { $0.closed == nil }
        holdsPlaces = data.holdsPlaces ?? false
        admissionAge = AdmissionAge(
            minimumAge: data.registration.restrictions.age?.minimumAge,
            checkedAtDoor: data.registration.restrictions.age?.checkedAtDoor
        )
        let booked = data.myBooking.flatMap { $0.status == "confirmed" ? $0 : nil }
        bookedAdmissions = booked.map { $0.admissions ?? 1 }
        bookedSeat = booked?.spot?.label
        bookedSeatId = booked?.spot.map { SpotIds.bare($0.id.rawValue) }
        blocks = data.activity?.registrationBlocks ?? []
    }
}

/// One showtime's tickets: ticket types and party size, a held seat on a seat
/// map, payment, codes, tip and the form — the web's session sheet.
@MainActor
@Observable
public final class SessionBookingModel {
    public enum Phase: Equatable, Sendable {
        case choosing
        case submitting
        case booked
        /// On the waitlist, at this position when the business shows it.
        case waitlisted(position: Int?)

        public var isWaitlisted: Bool {
            if case .waitlisted = self { return true }
            return false
        }
    }


    public private(set) var status: LoadStatus<BookableSession> = .idle
    public var tickets = TicketSelection(types: [], remainingCapacity: nil) {
        didSet {
            guard tickets != oldValue else { return }
            // A + or − the buyer taps makes every ticket theirs: none is
            // taken back when the pick shrinks.
            if !fittingTickets { ticketsAddedForPick = [:] }
            // A refusal answers the quantity the buyer asked for; once they
            // change it, it no longer does. A reload that keeps the order
            // (new capacity, same quantities) leaves it standing.
            if !fittingToPlacesLeft, tickets.quantities != oldValue.quantities {
                placeHold.clearRefusal()
                placesAdjusted = false
            }
            // A multi-seat pick prices each seat itself; the party never
            // trims it.
            // Only a party getting smaller gives seats back: a pick restored
            // before its tickets were chosen stays whole while they are.
            if !picksMany, tickets.partySize < oldValue.partySize { fitPickToParty() } else { updateLayout() }
            // A pass picked for a smaller party may not cover this one. Left
            // selected, the order would show a $0 total and no tip for a pass
            // the checkout no longer sends.
            if let creditId, !creditOptions.contains(where: { $0.id == creditId }) {
                self.creditId = nil
            } else {
                schedulePreview()
            }
        }
    }
    public private(set) var selectedSectionId: ID?
    /// Tickets the pick added per type — a companion seat's space brings a
    /// ticket — so they can be taken back when the pick shrinks.
    private var ticketsAddedForPick: [ID: Int] = [:]
    /// The bands a session link quoted (``TicketHandOff``), waiting for the
    /// session's own types to load.
    @ObservationIgnored private var pendingTickets: [TicketQuantity]?
    /// A seated show's quoted bands, one per seat, for the first seats
    /// picked: "2 Adult, 1 Student & senior" makes the first two seats
    /// Adult and the third Student & senior, as on the web. Dropped the
    /// moment the buyer changes a type themselves.
    public private(set) var ticketQuote: [ID]?
    private var fittingTickets = false
    public private(set) var layout: [Seat] = [] {
        didSet { for seat in layout { seatsSeen[seat.bareId] = seat } }
    }
    public private(set) var layoutRadius: Double = 0.5
    /// Where the seats on screen stand. Starts loading: a page drawn from
    /// the kept answer has no seats until the fresh load fetches them, and
    /// an empty map there read as a room with nothing to pick.
    public private(set) var seatsLoad: SeatsLoad = .loading
    /// The map's place is held by its skeleton while its seats are on the way.
    public var isLoadingSeats: Bool { seatsLoad == .loading }
    /// Try again is fetching the seats: the map stays `.failed`, with the
    /// error and its button in place, until the try lands, so a screen
    /// reader's focus isn't dropped by a swap to the skeleton.
    public private(set) var isRetryingSeats = false
    /// The seats on screen are the session page's kept read, drawn while
    /// this sheet's own are on the way: the map's size, not seats to pick.
    public private(set) var layoutFromKeptAnswer = false
    /// Bare ids of the seats this buyer holds, in the order they were held:
    /// one seat, or a wheelchair space and the companion seat sold with it.
    public private(set) var heldSeatIds: [String] = [] {
        didSet {
            syncSeatHold()
            syncPartySpots()
        }
    }
    /// When the seats this buyer holds lapse, as the last hold or read said.
    private var seatHoldExpiresAt: Date? {
        didSet { syncSeatHold() }
    }
    public private(set) var isHolding = false
    /// Seat taps the map has shown whose holds or releases are still on
    /// their way, in order — see `runSeatTap`.
    private var seatTapsPending = 0
    @ObservationIgnored private var seatTapWork: Task<Void, Never>?
    /// Bare ids picked on the map whose hold hasn't answered yet, counted
    /// per tap: a seat read meanwhile can't know them, and mustn't drop them
    /// from the pick.
    @ObservationIgnored private var pendingSeatIds: [String: Int] = [:]
    /// Bare ids let go on the map whose release hasn't gone out yet: a seat
    /// read meanwhile still sees them held, and mustn't put them back.
    @ObservationIgnored private var pendingReleaseIds: [String: Int] = [:]
    /// Counts every tap the map shows, so a refused tap knows whether
    /// another came after it.
    @ObservationIgnored private var seatTapCount = 0
    /// Bumped when the buyer leaves: a tap still queued is dropped, never
    /// sent after the holds were let go.
    @ObservationIgnored private var seatTapGeneration = 0
    public private(set) var seatMessage: String?
    /// Picking several seats at once — new tickets for a booking that already
    /// has its own — rather than the one seat a booking holds. Each tap holds
    /// or lets go of one seat (or a wheelchair space with its companion
    /// seat); the others stay held. Set before `load()`.
    var picksMany = false
    /// The most seats a multi-seat pick takes.
    var seatCap = 10 {
        didSet { if picksMany, seatCap != oldValue { updateLayout() } }
    }
    /// The seats held in a multi-seat pick (`heldSeatIds`), in the order they
    /// were picked — a wheelchair space before its companion seat. A seat in
    /// a section no longer on screen is read from the last map that drew it.
    var pickedSeats: [Seat] {
        let onScreen = Dictionary(layout.map { ($0.bareId, $0) }, uniquingKeysWith: { a, _ in a })
        return heldSeatIds.compactMap { id in
            guard var seat = onScreen[id] ?? seatsSeen[id] else { return nil }
            seat.state = .selected
            return seat
        }
    }
    /// Every seat a map has drawn, by bare id, so a pick can name and let go
    /// of a seat in a section it has since left.
    @ObservationIgnored private var seatsSeen: [String: Seat] = [:]
    /// Bumped when every pick is let go, so a hold still on its way back
    /// from before is let go too rather than joining a pick that has closed.
    @ObservationIgnored private var pickGeneration = 0
    /// Bare ids of the seats this pick held itself. Leaving lets only these
    /// go: a seat the key already held when the map loaded (from the booking
    /// screen, say) shows as picked but stays held.
    @ObservationIgnored private var heldHere: Set<String> = []
    public var creditId: ID? {
        didSet {
            // One way to pay: a credit picked puts back the pass to buy.
            if creditId != nil, buyPassId != nil { buyPassId = nil }
            if creditId != nil, giftCardId != nil { giftCardId = nil }
            schedulePreview()
        }
    }
    /// The held gift card picked to pay (its entitlement id); nil pays
    /// another way. One way to pay: picking it puts back a credit or a pass
    /// to buy.
    public var giftCardId: ID? {
        didSet {
            guard giftCardId != oldValue else { return }
            if giftCardId != nil {
                if creditId != nil { creditId = nil }
                if buyPassId != nil { buyPassId = nil }
                // The held card picked again puts a gift card code applied
                // from the sheet aside: an order spends one gift card.
                if appliedGiftCardCode != nil { appliedGiftCardCode = nil }
            }
            schedulePreview()
        }
    }
    /// The pass picked to buy and book with (the web's "Buy a pass"); nil
    /// pays another way.
    public var buyPassId: ID? {
        didSet {
            guard buyPassId != oldValue else { return }
            if buyPassId != nil, creditId != nil { creditId = nil }
            if buyPassId != nil, giftCardId != nil { giftCardId = nil }
            if let buyPassId { lastBuyPassId = buyPassId }
            schedulePassQuote()
        }
    }
    /// The pass last picked to buy, so "Buy a pass" picked again after the
    /// card comes back to it rather than to the first.
    @ObservationIgnored private var lastBuyPassId: ID?

    /// "Buy a pass" picked as the way to pay: the pass last picked there while
    /// it is still offered, else the first — the default the sheet opened on.
    public func chooseBuyPass() {
        let passes = buyablePasses
        buyPassId = passes.first { $0.id == lastBuyPassId }?.id ?? passes.first?.id
    }
    /// A pass order paid for whose fulfilment failed: a retry only completes
    /// it, never charges again.
    @ObservationIgnored private var paidPassPurchase: ID?
    /// The server's quote for the pass to buy, and which pass it priced.
    private(set) var passQuote: PreviewProductCheckoutQuery.Data.Preview?
    private var passQuoteId: ID?
    @ObservationIgnored private var passQuoteTask: Task<Void, Never>?
    /// Whether this sheet has already put the buyer on a credit. The server
    /// lists credits soonest-to-lapse first, so the first is the one to spend
    /// (the web's default too); done once, so a buyer who picks the card keeps it.
    private var preselectedCredit = false
    /// The kept answer's first credit, put on the first frame in the fresh
    /// read's place; the fresh read picks again while it is still the pick.
    @ObservationIgnored private var keptCreditId: ID?
    public var tipPercent = 0 {
        didSet { schedulePreview() }
    }
    /// The donation as typed, in dollars.
    public var donationText = "" {
        didSet { schedulePreview() }
    }
    /// What's typed in the code sheets; nothing is sent until it applies.
    /// Typing again takes back the last refusal's message.
    public var discountCode = "" {
        didSet { if discountCode != oldValue { discountCodeError = nil } }
    }
    public var giftCardCode = "" {
        didSet { if giftCardCode != oldValue { giftCardCodeError = nil } }
    }
    /// The codes the preview accepted, which every quote and the checkout
    /// carry.
    public private(set) var appliedDiscountCode: String?
    public private(set) var appliedGiftCardCode: String?
    public private(set) var discountCodeError: String?
    public private(set) var giftCardCodeError: String?
    public private(set) var isApplyingCode = false
    /// Who the booking is for. A guest prices with the viewer's guest passes.
    /// Who the booking just made was for. The session reloads once it's
    /// booked, and a viewer who now holds a place loses "Myself" from the
    /// options, so `attendee` moves on; the confirmation's room reads this.
    var bookedAttendee: Attendee?
    public var attendee: Attendee = .myself {
        didSet {
            guard attendee != oldValue else { return }
            if (attendee == .guest) != (oldValue == .guest) {
                creditId = nil
                keptCreditId = nil
                giftCardId = nil
                preselectedCredit = false
                Task { await load() }
            }
            schedulePreview()
        }
    }
    public var guestName = ""
    public var guestEmail = ""
    /// The guests the buyer brings beyond the primary place, each with the
    /// details the business asks for. One checkout books them all — a
    /// session item each — and on a map each has a spot of their own
    /// (`partySpots`).
    public private(set) var party = BookingParty() {
        didSet {
            guard party != oldValue else { return }
            // One seat per person: the map's limit moves with the party.
            if party.size != oldValue.size { updateLayout() }
            syncPartySpots()
            // A guest is one more place to pay for, named or not yet (the
            // quote stands in a placeholder): names don't change the
            // price, so the key is the count.
            if party.size != oldValue.size { schedulePreview() }
        }
    }
    /// The seat (bare id) each person in the party sits in, in row order —
    /// the primary place first — or nil for a row still to pick. Empty with
    /// no seat map, and on a ticket order, which counts seats on steppers.
    public private(set) var partySpots: [String?] = []
    public private(set) var form = RegistrationForm(blocks: [])
    public private(set) var phase: Phase = .choosing
    /// The booking has just landed and the pressed button is playing its
    /// check (``BookingSuccessDisc``): the booked page waits under it for
    /// ``BookingLanding/disc``, then takes the sheet. Never set for a
    /// waitlist place, which has no such moment.
    public private(set) var landing = false
    /// The booked page has played its arrival once: drawn again (a reload
    /// under it), it is simply there.
    var outcomeAssembled = false
    public var error: String?
    /// The pay bar's order summary, risen out of the bar as a tray.
    public var showsOrderSummary = false
    /// The buyer's tick on the door age rule's checkbox. Ticking it clears
    /// the row's error.
    public var ageRuleAccepted = false {
        didSet { if ageRuleAccepted { ageRuleInvalid = false } }
    }
    /// The age-rule row is marked: Pay was tapped unticked, or the server
    /// refused the checkout for it (`ageRuleAccepted` field error).
    public private(set) var ageRuleInvalid = false
    private(set) var preview: PreviewSessionCheckoutQuery.Data.Preview?
    /// The credit `preview` was priced with, so a quote for the card is never
    /// read as one for a pass (or the other way round) while the next lands.
    private var previewCreditId: ID?
    public private(set) var bookedSeatLabels: [String] = []
    /// The seats just booked (bare ids), and which party row sits on each —
    /// for the booked view's map.
    public private(set) var bookedSeatIds: [String] = []
    private(set) var bookedPartySpots: [String?] = []
    public private(set) var bookedAdmissions = 0
    /// What paid for the booking just made, and what is left on it: "Drop-In
    /// Class · 2 remaining" on a pass or membership, the amount on a card,
    /// nil when it was free — the web's booked row's payment facts.
    public private(set) var bookedPaymentLine: String?
    /// The same, as the booked step's payment card lines — the web's
    /// `BookedPaymentCard`, drawn by the session page's booked card too.
    public private(set) var bookedPaymentChipLines: [BookedPaymentChipLine] = []
    /// The order just placed's receipt, host-relative, for the payment
    /// card's ⋯ (View receipt).
    public private(set) var bookedReceiptLink: String?
    /// The code of the order just placed, from the checkout's answer; the
    /// session's own `myBooking` code once it is read back.
    public private(set) var bookedConfirmationCode: String?
    /// Booked only for others: each guest's place from the checkout's
    /// answer — who, which spot, its code, and what paid on the first — for
    /// the confirmation's "Added" step, as the session page draws it.
    public private(set) var bookedGuests: [BookedGuest] = []
    /// The first guest's booking, leading every guest's door code on the
    /// confirmation's check-in step (the others switch in its code sheet).
    public private(set) var bookedGuestCheckIn: BookingManagementModel?
    /// The booking just made, when it is a ticket order: its tickets are
    /// the confirmation's door step's stubs (``TicketStubList``), each
    /// opening its own pass.
    public private(set) var bookedTickets: BookingManagementModel?
    /// The confirmation's code: the checkout's, else the booking's as loaded.
    public var confirmationCode: String? {
        // A guest's booking is an order of its own: never the viewer's code.
        if bookedAttendee == .guest { return bookedConfirmationCode }
        return bookedConfirmationCode ?? detail?.myConfirmationCode
    }
    /// The buyer's place in a high-demand session's waiting room; nil before
    /// they join and after an admission lapses. See `inWaitingRoom`.
    public private(set) var waitingRoom: WaitingRoomPlace?
    @ObservationIgnored private var waitingRoomTicket: String?

    let host: VerticalsHost
    public let sessionId: ID
    /// Keeps the buyer's holds together, and survives a relaunch so a seat
    /// they held is still theirs when they come back.
    let holderKey: String
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var paidPurchase: ID?
    @ObservationIgnored private var stage: SeatMapStage?
    @ObservationIgnored private var markings: [SpotMapMarking] = []
    /// The registration form was built from the kept answer, before the
    /// first load.
    @ObservationIgnored private var formFromCache = false
    /// A load has answered since the page opened. Until one has, the page
    /// may be the kept answer, without this buyer's holds, passes or seats,
    /// so a failed or cancelled load can't leave it standing as if loaded.
    /// Observed: Continue and Pay wait on it.
    public private(set) var loadedFresh = false

    /// Whether a pick can be more than one seat: a companion seat with its
    /// wheelchair space. Off when moving one booking's seat.
    let picksPairs: Bool

    /// Opens the waiting room's socket; a fake in tests.
    let connectWaitingRoom: WaitingRoomConnect

    /// The general-admission places Continue holds on a capped session, and
    /// the countdown beside Pay — for the held seats too.
    public let placeHold: PlaceHoldModel
    /// The order was just lowered to what is left, for the notice to say so.
    public private(set) var placesAdjusted = false
    @ObservationIgnored private var fittingToPlacesLeft = false

    public init(
        host: VerticalsHost,
        sessionId: ID,
        defaults: UserDefaults = .standard,
        picksPairs: Bool = true,
        connectWaitingRoom: @escaping WaitingRoomConnect = { URLSessionWaitingRoomTransport(url: $0) }
    ) {
        self.host = host
        self.sessionId = sessionId
        self.picksPairs = picksPairs
        self.connectWaitingRoom = connectWaitingRoom
        let holderKey = Self.holderKey(for: sessionId, defaults: defaults)
        self.holderKey = holderKey
        pendingTickets = TicketHandOff.shared.take(for: sessionId)
        let client = host.client, session = EntityRef(id: sessionId)
        let admission = AdmissionTokenBox()
        placeHold = PlaceHoldModel(
            request: { places in
                let result = try? await client.run(HoldSessionPlacesMutation(variables: .init(
                    session: session, places: places, holderKey: holderKey,
                    admissionToken: admission.read()
                ))).holdSessionPlaces
                guard let result else { return nil }
                return PlaceHoldAnswer(
                    hold: result.hold.map { .init(places: $0.places, expiresAt: $0.expiresAt.date, scarce: $0.scarce) },
                    refusal: result.refusal,
                    placesLeft: result.placesLeft,
                    serverTime: result.serverTime.date,
                    failed: result.hold == nil && result.refusal == nil && !result.errors.isEmpty
                )
            },
            release: {
                _ = try? await client.run(ReleaseSessionPlacesMutation(variables: .init(
                    session: session, holderKey: holderKey
                )))
            },
            places: ticketsLabel
        )
        admission.read = { [weak self] in self?.admissionToken }
        placeHold.places = { [weak self] count in self?.placesLabel(count) ?? ticketsLabel(count) }
        placeHold.heldPlaces = { [weak self] count in self?.heldPlacesLabel(count) ?? ticketsLabel(count) }
        placeHold.waitlistOpen = { [weak self] in self?.joinsWaitlist ?? false }
        // Opens on the session as it was last time, so the page draws at
        // once and `load` refreshes it in place. Only what the page draws is
        // taken from the kept answer: holds, seats, credits and the guest
        // buyer wait for the fresh one, since a kept hold may long have
        // lapsed. Set here in the initializer, so no observer runs ahead of
        // the load (a quote for stale prices, a layout with no seats).
        if let detail = Self.cachedDetail(host: host, sessionId: sessionId, holderKey: holderKey) {
            tickets = TicketSelection(
                types: detail.ticketRows,
                remainingCapacity: detail.remainingCapacity,
                maxTicketsPerOrder: detail.maxTicketsPerOrder
            )
            form = RegistrationForm(data: detail.blocks, registrationType: .individual)
            formFromCache = true
            stage = detail.stage
            markings = detail.markings
            status = .loaded(detail)
            // The room as the session page last read it: drawn, still, in
            // the skeleton's place, so the sheet opens at the size the map
            // will be rather than growing round it when the seats land.
            if !detail.opensSectionFirst, let kept = Self.keptSeats(host: host, sessionId: sessionId, detail: detail) {
                layout = SeatLayout.resolving(kept, held: [], maxSeats: 1)
                layoutRadius = SeatLayout(seats: kept).seatRadius
                layoutFromKeptAnswer = true
            }
            // The way to pay the session page already named ("Use your 10
            // Class Package"), so the total never opens on the card price and
            // flips to credits when the fresh read lands. The fresh read
            // picks again unless the buyer has.
            if let first = BookingCreditOption.offered(detail.creditOptions, units: 1, startsAt: detail.startAt).first {
                creditId = first.id
                keptCreditId = first.id
            }
        }
    }

    /// The key this device holds a session's places under, made the first
    /// time and kept, so a sheet opened again finds its holds.
    static func holderKey(for sessionId: ID, defaults: UserDefaults = .standard) -> String {
        let key = "sessions.spotHolder.\(SpotIds.bare(sessionId.rawValue))"
        if let stored = defaults.string(forKey: key) { return stored }
        let made = "checkout:\(UUID().uuidString.lowercased())"
        defaults.set(made, forKey: key)
        return made
    }

    /// Reads what the booking sheet opens on — the session as this device
    /// books it, and its room's seats — while the session page is up, so the
    /// sheet's first frame has the map's size and the way to pay rather
    /// than a skeleton that grows and a total that flips. Both answers are
    /// kept by the client; nothing is held. Only a room of a few sections:
    /// an arena opens section by section anyway.
    public static func prefetch(host: VerticalsHost, sessionId: ID, defaults: UserDefaults = .standard) async {
        let client = host.client
        let query = SessionBookingQuery(variables: .init(id: sessionId, spotHolderKey: holderKey(for: sessionId, defaults: defaults), forGuest: false))
        guard let data = try? await client.run(query), let session = data.session,
              let detail = BookableSession(data: session, me: data.me, botChallengeSiteKey: nil),
              !detail.opensSectionFirst else { return }
        let sections = detail.sections.filter(\.assigned)
        guard !sections.isEmpty, sections.count <= bookedSectionReads else { return }
        await withTaskGroup(of: Void.self) { group in
            for section in sections {
                group.addTask { _ = try? await client.run(BookedSectionSpotsQuery(sessionId: sessionId, section: section.id)) }
            }
        }
    }

    /// The seats of every section as last kept with no holder key (the
    /// session page's ``prefetch(host:sessionId:)``, or a booked room); nil
    /// unless every section was.
    private static func keptSeats(host: VerticalsHost, sessionId: ID, detail: BookableSession) -> [Seat]? {
        let sections = detail.sections.filter(\.assigned)
        guard !sections.isEmpty else { return nil }
        var seats: [Seat] = []
        for section in sections {
            guard let spotMap = host.client.cached(BookedSectionSpotsQuery(sessionId: sessionId, section: section.id))?.session?.spotMap else { return nil }
            seats += SeatLayout(
                spots: spotMap.map.spots,
                unavailable: spotMap.unavailable,
                viewerHeld: [],
                viewerOwned: spotMap.viewerSpotIds,
                selected: [],
                pairedCompanions: spotMap.pairedCompanionSpots,
                maxSeats: 1,
                sectionName: sections.count > 1 ? section.name : nil,
                sectionId: section.id,
                blocks: detail.spotBlocks
            ).seats
        }
        return seats.isEmpty ? nil : seats
    }

    /// The session as last loaded for this viewer and holder key, booking
    /// for themselves (the attendee every page opens on) — else as the
    /// booked page last read it, with no key (`bookedRoom`), which is what
    /// Update booking opens on. Only what the page draws is taken from it,
    /// so the key's own holds are never missed for long.
    private static func cachedDetail(host: VerticalsHost, sessionId: ID, holderKey: String) -> BookableSession? {
        for key in [holderKey, nil] as [String?] {
            let query = SessionBookingQuery(variables: .init(id: sessionId, spotHolderKey: key, forGuest: false))
            guard let cached = host.client.cached(query), let session = cached.session else { continue }
            return BookableSession(data: session, me: cached.me, botChallengeSiteKey: cached.services?.botChallenge.siteKey)
        }
        return nil
    }

    /// A count of places in the session's own noun: tickets for a show,
    /// people for a class — so a capped class never reads as a ticketed show.
    func placesLabel(_ count: Int) -> String {
        detail?.saysTicketsForPlaces == false ? L10n.string("manage.people \(count)") : ticketsLabel(count)
    }

    /// What a place hold keeps, counted: "2 tickets" on a performance,
    /// otherwise "2 spots".
    func heldPlacesLabel(_ count: Int) -> String {
        detail?.saysTicketsForPlaces == false ? L10n.string("placeHold.spots \(count)") : ticketsLabel(count)
    }

    /// Whether the checkout's progress line runs along the bar (or the order
    /// summary standing on it): while the places are held or the booking is
    /// made — never while Stripe's own sheet stands over it, where the buyer
    /// is choosing, not waiting.
    /// The booking's outcome is the page: a waitlist place at once, a booked
    /// one once its button has played the check.
    public var showsOutcome: Bool {
        (phase == .booked && !landing) || phase.isWaitlisted
    }

    public var showsCheckoutProgress: Bool {
        (phase == .submitting && !host.isPresentingPayment) || placeHold.holding
    }

    /// The held seats' countdown, for a single pick (an addition to a
    /// booking shows none).
    private func syncSeatHold() {
        guard !picksMany, !heldSeatIds.isEmpty, let seatHoldExpiresAt else {
            placeHold.seatHold = nil
            return
        }
        placeHold.seatHold = (seatHoldExpiresAt, heldSeatIds.count, TimeInterval(detail?.seatHoldSeconds ?? 600))
    }

    public var detail: BookableSession? {
        if case .loaded(let detail) = status { return detail }
        return nil
    }

    /// A signed-out buyer's details, at a business that takes guests — made
    /// once the session loads and says so.
    public private(set) var guest: GuestBuyer?

    /// Checking out as a guest: signed out, at a business that takes guests.
    public var checksOutAsGuest: Bool {
        !host.isSignedIn && guest != nil
    }

    /// The Sessions account offered on the outcome, to a buyer who booked (or
    /// joined the waitlist) as a guest: snapshotted as the booking lands, so
    /// it keeps the address they booked with. Nil for a signed-in booking.
    public private(set) var guestAccountOffer: GuestAccountOffer?

    /// Whether the outcome offers the buyer their Sessions account: booked
    /// as a guest, and still signed out.
    public var showsCreateAccountOffer: Bool {
        (phase == .booked || phase.isWaitlisted) && guestAccountOffer?.isShown == true
    }

    /// The offer for a guest's booking that just landed.
    private func makeGuestAccountOffer(_ detail: BookableSession, waitlisted: Bool) -> GuestAccountOffer? {
        guard checksOutAsGuest else { return nil }
        return GuestAccountOffer.make(
            host: host,
            buyer: guest?.input,
            businessName: detail.businessName,
            businessIconURL: detail.businessIconURL,
            context: waitlisted ? .waitlist : .booking
        )
    }

    /// The held seats, in the order they were held.
    public var heldSeats: [Seat] {
        heldSeatIds.compactMap { id in layout.first { $0.bareId == id } }
    }

    /// The held seats' labels in seat order — C7 and C8, not the order they
    /// were held — as the web's readout lists them.
    public var heldSeatLabels: [String] {
        heldSeats.sorted { ($0.rowLabel, $0.x) < ($1.rowLabel, $1.x) }.map(\.label)
    }

    /// The first seat held — the one a single-seat pick is.
    public var heldSeat: Seat? { heldSeats.first }

    /// How many seats one pick can take. One when the session sells one
    /// admission, as on the web. A seat-driven pick takes a seat per ticket,
    /// up to the web's ten an order and the ticket types' own limits; moving
    /// one booking's seat takes one.
    var maxSeats: Int {
        // An addition to a booking takes up to its cap of seats, pairs too.
        if picksMany { return seatCap }
        guard picksPairs else { return 1 }
        // A class seats its party: a spot for the buyer and each guest.
        guard tickets.sellsTicketTypes else { return min(Self.maxSeatsPerOrder, party.size) }
        return min(Self.maxSeatsPerOrder, max(1, tickets.largestParty))
    }

    /// The web's `MAX_SEATS_PER_ORDER`.
    static let maxSeatsPerOrder = BookingParty.maxSize

    /// A class booked for more than one person on a seat map: each tap
    /// picks one more seat (or lets one go), up to a seat each, rather than
    /// swapping the one seat a booking holds.
    var partyPicks: Bool {
        !picksMany && picksPairs && !tickets.sellsTicketTypes && party.size > 1
    }

    /// The places this order takes: the tickets on a ticket order, otherwise
    /// one for the buyer's place and one for each guest.
    public var placesCount: Int {
        tickets.sellsTicketTypes ? tickets.partySize : party.size
    }

    /// The seat step is seat-driven, as on the web: every seat picked is a
    /// ticket, a tap adds a seat (or lets one go) rather than replacing the
    /// pick, and a ticket type's + and − pick and let go of seats. Not for
    /// an addition to a booking (`picksMany`, its own flow) or for moving a
    /// booking's one seat.
    public var seatDriven: Bool {
        guard !picksMany, picksPairs, let detail else { return false }
        return detail.requiresSeat && tickets.sellsTicketTypes
    }

    public var selectedSection: SeatSection? {
        detail?.sections.first { $0.id == selectedSectionId }
    }

    /// The viewer's name and photo as last read, for their face.
    public private(set) var viewerNameSeen: String?
    public private(set) var viewerAvatarSeen: URL?

    /// The first read in flight, and whether it books a guest: a second
    /// `load` before the first answer joins it rather than racing it.
    @ObservationIgnored private var firstRead: (forGuest: Bool, task: Task<Void, Never>)?

    /// Reads the session, then its seats.
    ///
    /// A freshly opened sheet starts two loads at once — the sheet's own task
    /// and `LoadingView`'s retry of its idle status — and two reads of the
    /// session and its seats racing each other could land in either order:
    /// one failing after the other drew the page, or a hand-off's tickets
    /// spent by the first and missed by the second. So until the first
    /// answer, a load for the same attendee joins the one in flight. Later
    /// loads (a refresh, after booking) read afresh, and cancelling the caller
    /// still cancels its read.
    public func load() async {
        let forGuest = attendee == .guest
        if !loadedFresh, let pending = firstRead, pending.forGuest == forGuest {
            await pending.task.value
            return
        }
        let task = Task { await read() }
        if !loadedFresh { firstRead = (forGuest, task) }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if firstRead?.task == task { firstRead = nil }
    }

    private func read() async {
        switch status {
        case .idle, .failed: status = .loading
        case .loading, .loaded: break
        }
        do {
            let data = try await fetch(SessionBookingQuery(variables: .init(
                id: sessionId,
                spotHolderKey: holderKey,
                forGuest: attendee == .guest
            )))
            guard let session = data.session,
                  let detail = BookableSession(data: session, me: data.me, botChallengeSiteKey: data.services?.botChallenge.siteKey) else {
                status = .failed(L10n.string("checkout.error.generic"))
                return
            }
            loadedFresh = true
            // The viewer's name and photo as last read: a later read that
            // comes back without them never turns their face back into "?".
            if let name = detail.viewerName { viewerNameSeen = name }
            if let url = detail.viewerAvatarURL { viewerAvatarSeen = url }
            // Built whole, then set once: an empty party on the way would
            // read as a shrink and let a held companion seat go.
            var next = TicketSelection(
                types: detail.ticketRows,
                remainingCapacity: detail.remainingCapacity,
                maxTicketsPerOrder: detail.maxTicketsPerOrder
            )
            for type in detail.ticketTypes where tickets.quantity(type) > 0 {
                next.setQuantity(tickets.quantity(type), for: type)
            }
            // A hand-off's bands, once the session's own have loaded. On a
            // seated show the seats are the order, so they wait for the
            // first seats picked; otherwise they are the party.
            if let quoted = pendingTickets, next.sellsTicketTypes {
                pendingTickets = nil
                if detail.requiresSeat, picksPairs, !picksMany {
                    let quote = next.seatQuote(quoted, limit: Self.maxSeatsPerOrder)
                    ticketQuote = quote.isEmpty ? nil : quote
                    next = next.quotedForSeats(heldSeatIds.count, quote: quote)
                } else {
                    next = next.applying(quoted)
                }
            }
            fittingTickets = true
            tickets = next
            fittingTickets = false
            // The form drawn from the kept answer gives way to the fresh one.
            if form.blocks.isEmpty || formFromCache {
                form = RegistrationForm(data: detail.blocks, registrationType: .individual)
                formFromCache = false
            }
            // A multi-seat pick takes the key's holds from the map, section
            // by section (`loadSeats`).
            if !picksMany, heldSeatIds.isEmpty {
                heldSeatIds = detail.viewerHeldSpotIds.map { SpotIds.bare($0.rawValue) }
            }
            if !detail.viewerHeldSpotIds.isEmpty { seatHoldExpiresAt = detail.viewerHoldExpiresAt }
            stage = detail.stage
            markings = detail.markings
            status = .loaded(detail)
            syncPartySpots()
            if !preselectedCredit {
                preselectedCredit = true
                // The kept answer's pick gives way to the fresh one's, unless
                // the buyer has picked since — the card, another credit, a
                // gift card or a pass to buy, all of which move off the kept
                // credit.
                let kept = keptCreditId
                keptCreditId = nil
                let pickedOnKept = kept != nil && (creditId != kept || buyPassId != nil || giftCardId != nil)
                if !pickedOnKept {
                    if creditId == nil || creditId == kept { creditId = creditOptions.first?.id }
                    // No pass or membership leads: a gift card held here is next,
                    // as the server orders them (the web's first option).
                    if creditId == nil, buyPassId == nil, giftCardId == nil { giftCardId = offeredGiftCard?.id }
                    // Nothing held to spend: start on buying a pass, on its first
                    // — an intro offer whenever the buyer can take one, which is
                    // the offer made for exactly this buyer (the web's default) —
                    // unless it costs as much as one place paid by card.
                    if creditId == nil, buyPassId == nil, giftCardId == nil {
                        buyPassId = BuyablePass.preselected(in: buyablePasses, cardSubtotal: detail.price)?.id
                    }
                }
            }
            // A guest-only session books other people, which needs an account
            // to book them from — the web signs that viewer in, too.
            if guest == nil, detail.guestCheckout.enabled, detail.participantsMode != .guestOnly {
                guest = GuestBuyer(siteKey: detail.guestCheckout.siteKey)
            }
            let options = attendeeOptions
            if !options.contains(attendee), let first = options.first {
                attendee = first
            }
            if !detail.sections.isEmpty, !detail.opensSectionFirst {
                await loadSeats(detail.sections.filter(\.assigned))
            } else if let selectedSectionId {
                await selectSection(selectedSectionId)
            }
            fitTicketsToPick()
            schedulePreview()
        } catch where error.isCancellation {
            // The view left before the first answer: back to idle, so
            // `LoadingView` loads again when it returns, rather than a
            // skeleton, or the kept page with no seats, that nothing reloads.
            if !loadedFresh { status = .idle }
        } catch {
            // The kept answer alone isn't a page to book from: say so, with
            // Try again. A later refresh that fails keeps the page it has.
            if !loadedFresh { status = .failed(error.userFacingMessage) }
        }
    }

    /// Runs a read, once more after a beat when it fails in a way the next
    /// try may not: a dropped connection, a busy server. The first read of a
    /// sheet is the one a reused, server-closed connection tends to lose.
    private func fetch<Op: GraphQLOperation>(_ operation: Op) async throws -> Op.Data {
        do {
            return try await host.client.run(operation)
        } catch where Self.mayPassOnRetry(error) {
            try await Task.sleep(for: retryDelay)
            return try await host.client.run(operation)
        }
    }

    /// How long a failed read waits before its one retry; none in tests.
    @ObservationIgnored var retryDelay: Duration = .milliseconds(400)

    /// A failure a second try may not meet: the network or the server, never
    /// a cancellation, a signed-out viewer or an answer that can't be read.
    /// Nor a GraphQL error: the resolver answered, and a session it can't
    /// find or a viewer it refuses answers the same 400 ms later.
    static func mayPassOnRetry(_ error: any Error) -> Bool {
        guard !error.isCancellation, let error = error as? GraphQLClientError else { return false }
        switch error {
        case .transport, .missingData: return true
        case .httpStatus(let code, _): return code == 0 || code == 429 || code >= 500
        case .graphQLErrors, .unauthorized, .decoding, .encoding: return false
        }
    }

    /// Fetches the seats again after they failed to load.
    public func retrySeats() async {
        guard !isRetryingSeats else { return }
        isRetryingSeats = true
        defer { isRetryingSeats = false }
        if let selectedSectionId, detail?.opensSectionFirst == true {
            await selectSection(selectedSectionId)
        } else {
            await loadSeats(seatedSections)
        }
    }

    // MARK: Seats

    public func selectSection(_ id: ID) async {
        guard let section = detail?.sections.first(where: { $0.id == id }), section.assigned else { return }
        selectedSectionId = id
        await loadSeats([section])
    }

    public func showAllSections() {
        selectedSectionId = nil
        layout = []
    }

    /// Seats the sections on screen: one section when the map opens section
    /// first, otherwise every section, fetched section by section.
    ///
    /// A map that fails with no seats on screen says so, with Try again
    /// (`seatsLoad`), never an empty room with nothing to pick. One that
    /// fails over seats already drawn keeps them.
    private func loadSeats(_ sections: [SeatSection]) async {
        if layout.isEmpty, !isRetryingSeats { seatsLoad = .loading }
        do {
            var seats: [Seat] = []
            var viewerHeld: [String] = []
            for section in sections {
                let data = try await fetch(SessionSectionSpotsQuery(variables: .init(
                    id: sessionId,
                    section: EntityRef(id: section.id),
                    spotHolderKey: holderKey
                )))
                // A section the session seats, answered with no map, is a
                // map that didn't load, not a room with no seats.
                guard let spotMap = data.session?.spotMap else { throw GraphQLClientError.missingData }
                viewerHeld += spotMap.viewerHeldSpotIds.map { SpotIds.bare($0.rawValue) }
                if !picksMany, heldSeatIds.isEmpty {
                    heldSeatIds = spotMap.viewerHeldSpotIds.map { SpotIds.bare($0.rawValue) }
                        .filter { pendingReleaseIds[$0] == nil }
                }
                seats += SeatLayout(
                    spots: spotMap.map.spots,
                    unavailable: spotMap.unavailable,
                    viewerHeld: spotMap.viewerHeldSpotIds,
                    viewerOwned: spotMap.viewerSpotIds,
                    // Several picked: every seat this key holds is one.
                    selected: picksMany ? nil : heldSeatIds,
                    pairedCompanions: spotMap.pairedCompanionSpots,
                    maxSeats: maxSeats,
                    sectionName: sections.count > 1 ? section.name : nil,
                    sectionId: section.id,
                    blocks: detail?.spotBlocks ?? [:]
                ).seats
            }
            if picksMany || seatDriven || partyPicks {
                // Seats held under this key from an earlier visit are still
                // this pick's — those off screen as they were, those on
                // screen while the key still holds them — in the order they
                // were picked, then any the key holds that the pick hadn't.
                let onScreen = Set(seats.map(\.bareId))
                let fresh = viewerHeld.filter { onScreen.contains($0) && pendingReleaseIds[$0] == nil }
                var picked = heldSeatIds.filter { !onScreen.contains($0) || fresh.contains($0) || pendingSeatIds[$0] != nil }
                for id in fresh where !picked.contains(id) {
                    picked.append(id)
                }
                heldSeatIds = picked
            }
            // Sections the session seats, answered with no seats at all, are
            // a map that didn't come, not an empty room: drawn, it was a map
            // of no height with Continue held back and nothing to pick.
            guard sections.isEmpty || !seats.isEmpty else { throw GraphQLClientError.missingData }
            // Spaces before their companion seats, as the checkout deals them.
            let companions = Set(seats.filter(\.isPairedCompanion).map(\.bareId))
            heldSeatIds = heldSeatIds.filter { !companions.contains($0) } + heldSeatIds.filter(companions.contains)
            layout = SeatLayout.resolving(seats, held: heldSeatIds, maxSeats: maxSeats)
            layoutRadius = SeatLayout(seats: seats).seatRadius
            layoutFromKeptAnswer = false
            seatsLoad = .loaded
        } catch {
            // Cancelled too: nothing else would fetch these seats again. The
            // kept read's seats were never this sheet's to pick from.
            seatsLoad = layout.isEmpty || layoutFromKeptAnswer ? .failed : .loaded
        }
    }

    /// The sections whose seats are loaded.
    private var seatedSections: [SeatSection] {
        guard let detail else { return [] }
        if !detail.opensSectionFirst { return detail.sections.filter(\.assigned) }
        return detail.sections.filter { $0.id == selectedSectionId }
    }

    /// The drawn extent of the loaded seats and the stage.
    ///
    /// Each seat counts with the box its drawing covers, turned with its row:
    /// a reformer is far longer than the gap to its neighbour, and padding the
    /// centres by that gap ran a studio's outer reformers off the sheet's edge.
    /// It is the drawing, not its block's cell: a reformer is a third as wide
    /// as its cell, and fitting the cells left empty floor past both ends of
    /// every row, so the room drew small in a wide card.
    public var seatBounds: (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        guard !layout.isEmpty else { return nil }
        var box = (minX: Double.infinity, minY: Double.infinity, maxX: -Double.infinity, maxY: -Double.infinity)
        for seat in layout {
            let half = seatDrawnFootprint(seat)
            box.minX = min(box.minX, seat.x - half.x)
            box.maxX = max(box.maxX, seat.x + half.x)
            box.minY = min(box.minY, seat.y - half.y)
            box.maxY = max(box.maxY, seat.y + half.y)
        }
        if let stage {
            box.minX = min(box.minX, stage.x - stage.width / 2)
            box.maxX = max(box.maxX, stage.x + stage.width / 2)
            box.minY = min(box.minY, stage.y - stage.depth / 2)
            box.maxY = max(box.maxY, stage.y + stage.depth / 2)
        }
        // A hair of room round the drawings, a share of the narrowest one.
        let narrowest = layout.map { seat in
            let half = seatDrawnFootprint(seat)
            return min(half.x, half.y) * 2
        }.min() ?? layoutRadius * 2
        let pad = narrowest * 0.15
        var padded = (minX: box.minX - pad, minY: box.minY - pad, maxX: box.maxX + pad, maxY: box.maxY + pad)
        // The street outside sits past the seats' own padding, so it is taken
        // in after it, with a hair of room so its capitals don't touch the edge.
        let edge = layoutRadius * 0.3
        for marking in markings {
            padded.minX = min(padded.minX, marking.x - marking.extentX / 2 - edge)
            padded.maxX = max(padded.maxX, marking.x + marking.extentX / 2 + edge)
            padded.minY = min(padded.minY, marking.y - marking.extentY / 2 - edge)
            padded.maxY = max(padded.maxY, marking.y + marking.extentY / 2 + edge)
        }
        return padded
    }

    /// The shortest side a seat is drawn with, in map units: what has to stay
    /// big enough to tap and read.
    public var seatMinimumSize: Double {
        layout.map { seat in
            let half = seatFootprint(seat, turned: false)
            return min(half.x, half.y) * 2
        }.min() ?? layoutRadius * 2
    }

    /// Half the box `seat`'s drawing covers on the map, turned with its row:
    /// what the picker fits and letters its rows against. The tap target
    /// keeps the wider ``seatFootprint(_:turned:)``.
    func seatDrawnFootprint(_ seat: Seat) -> (x: Double, y: Double) {
        let fallback = layoutRadius * 2 / SpotIconDrawing.fill
        return SpotMapFit.drawnHalfExtent(
            icon: seat.icon,
            wheelchair: seat.wheelchair,
            cellWidth: seat.cell?.width ?? fallback,
            cellDepth: seat.cell?.depth ?? fallback,
            rotation: seat.rotation
        )
    }

    /// Half the box a seat's drawing fills — its block's cell, or the
    /// picker's own spacing when the block isn't known — turned with its row.
    func seatFootprint(_ seat: Seat, turned: Bool = true) -> (x: Double, y: Double) {
        let fallback = layoutRadius * 2 / SpotIconDrawing.fill
        let width = (seat.cell?.width ?? fallback) * SpotIconDrawing.fill
        let depth = (seat.cell?.depth ?? fallback) * SpotIconDrawing.fill
        guard turned else { return (width / 2, depth / 2) }
        let radians = seat.rotation * .pi / 180
        let cosine = abs(cos(radians)), sine = abs(sin(radians))
        return ((width * cosine + depth * sine) / 2, (width * sine + depth * cosine) / 2)
    }

    public var seatStage: SeatMapStage? { stage }

    /// The room around the spots: the street outside, walls, the way in.
    public var seatMarkings: [SpotMapMarking] { markings }

    /// Picks a seat the moment it's tapped, then holds it (swapping away
    /// releases the old pick), or lets the held seat go when it's tapped
    /// again. A companion seat sold with its wheelchair space picks a free
    /// space with it, and the order grows to a ticket for each.
    ///
    /// The map answers the tap at once, as the web's does: the hold follows
    /// behind it (``runSeatTap(_:)``), and a seat the server refuses comes
    /// back out of the pick with the reason.
    public func toggleSeat(_ seat: Seat) async {
        guard !seatTapsBlocked, phase == .choosing else { return }
        if picksMany || seatDriven || partyPicks {
            seatMessage = nil
            await togglePickedSeat(seat)
            return
        }
        guard let tap = SeatLayout.tap(seat, in: layout, held: heldSeatIds) else { return }
        seatMessage = nil
        let before = heldSeatIds
        switch tap {
        case .release(let ids):
            seatTapCount += 1
            heldSeatIds.removeAll(where: ids.contains)
            fitTicketsToPick()
            updateLayout()
            Self.count(ids, into: &pendingReleaseIds)
            await runSeatTap { await self.release(ids) } after: { Self.uncount(ids, from: &self.pendingReleaseIds) }
        case .hold(let ids, let releasing):
            seatTapCount += 1
            let tap = seatTapCount
            let kept = before.filter { !releasing.contains($0) }
            heldSeatIds = kept + ids.filter { !kept.contains($0) }
            fitTicketsToPick()
            updateLayout()
            Self.count(ids, into: &pendingSeatIds)
            await runSeatTap {
                await self.settleHold(seat, ids: ids, releasing: releasing, before: before, tap: tap)
            } after: { Self.uncount(ids, from: &self.pendingSeatIds) }
        }
    }

    /// The hold behind a single-seat tap the map already shows as picked.
    private func settleHold(_ seat: Seat, ids: [String], releasing: [String], before: [String], tap: Int) async {
        do {
            let result = try await host.client.run(HoldSpotsMutation(variables: .init(
                session: EntityRef(id: sessionId), spots: refs(ids), holderKey: holderKey,
                admissionToken: admissionToken
            ))).holdSpots
            let held = Set(result.heldSpots.map { SpotIds.bare($0.id.rawValue) })
            // A turn that ran out while picking: the hold was refused, and
            // the screen goes back to the line.
            if admissionLapsed {
                await unpick(ids, held: held, before: before, tap: tap, releasing: releasing)
                seatMessage = result.errors.combinedMessage
                rejoinIfAdmissionLapsed()
                return
            }
            if ids.allSatisfy(held.contains) {
                seatHoldExpiresAt = result.expiresAt?.date ?? seatHoldExpiresAt
                if ids.count > 1 { announcePick() }
                await release(releasing)
                return
            }
            // Half a pair is no pick: a space without the companion it was
            // taken for, or a companion the hold refused alone. What was
            // newly held goes back; a seat already theirs that came back
            // lost is gone from the pick.
            await unpick(ids, held: held, before: before, tap: tap, releasing: releasing)
            let lost = ids.first { !held.contains($0) } ?? seat.bareId
            if lost != seat.bareId {
                // The space beside the tapped companion is the news.
                seatMessage = String(format: L10n.string("showtimes.spaceTaken %@"), seat.label)
            } else {
                seatMessage = result.errors.combinedMessage
                    ?? String(format: L10n.string("showtimes.seatTaken %@"), seat.label)
            }
            announceSeatMessage()
        } catch {
            await unpick(ids, held: [], before: before, tap: tap, releasing: releasing)
            seatMessage = error.userFacingMessage
            announceSeatMessage()
            rejoinIfAdmissionLapsed()
        }
        await loadSeats(seatedSections)
    }

    /// A seat the map showed picked came back out: said aloud, since a
    /// VoiceOver user heard it picked and the message under the map isn't
    /// read on its own.
    private func announceSeatMessage() {
        guard let seatMessage else { return }
        AccessibilityNotification.Announcement(seatMessage).post()
    }

    private static func count(_ ids: [String], into counts: inout [String: Int]) {
        for id in ids { counts[id, default: 0] += 1 }
    }

    private static func uncount(_ ids: [String], from counts: inout [String: Int]) {
        for id in ids {
            let left = (counts[id] ?? 1) - 1
            counts[id] = left > 0 ? left : nil
        }
    }

    /// Takes back a tap the server didn't hold. When nothing was tapped since
    /// (`tap` is still the last), the pick goes back to what it was — the
    /// seat a swap was leaving is still held, so it stays the buyer's — less
    /// any seat the hold lost. Otherwise just this tap's seats leave the
    /// pick, and a seat the swap was leaving is let go.
    private func unpick(_ ids: [String], held: Set<String>, before: [String], tap: Int, releasing: [String]) async {
        let lost = Set(ids.filter { !held.contains($0) })
        if tap == seatTapCount {
            heldSeatIds = before.filter { !lost.contains($0) }
        } else {
            heldSeatIds.removeAll { ids.contains($0) && (!before.contains($0) || lost.contains($0)) }
            await release(releasing.filter { !heldSeatIds.contains($0) })
        }
        // What this hold newly took goes back.
        await release(ids.filter { held.contains($0) && !heldSeatIds.contains($0) })
        fitTicketsToPick()
        updateLayout()
    }

    /// A seat tap's trip to the server, after the map has shown it. Taps
    /// keep coming while one is on its way, so their holds and releases go
    /// out one after another, in the order they were tapped: each answers
    /// against the server as the taps before it left it. Continue (and
    /// anything else that holds seats) waits on `isHolding` until the last
    /// has answered.
    ///
    /// A tap still queued when the buyer leaves (`releaseHolds`) is dropped;
    /// `after` runs either way.
    private func runSeatTap(_ work: @escaping @MainActor () async -> Void, after: @escaping @MainActor () -> Void = {}) async {
        let previous = seatTapWork
        let generation = seatTapGeneration
        seatTapsPending += 1
        isHolding = true
        let task = Task { @MainActor in
            await previous?.value
            if generation == self.seatTapGeneration { await work() }
            after()
        }
        seatTapWork = task
        await task.value
        seatTapsPending -= 1
        if seatTapsPending == 0 {
            seatTapWork = nil
            isHolding = false
        }
    }

    /// Whether a seat tap has to wait: something other than a tap — a
    /// ticket stepper's seat, Clear — is holding. Taps behind taps don't.
    public var seatTapsBlocked: Bool { isHolding && seatTapsPending == 0 }
    /// Says what a pair hold picked, since the buyer tapped one seat.
    private func announcePick() {
        guard let pick = seatsLabel(heldSeatLabels) else { return }
        AccessibilityNotification.Announcement("\(pick), \(ticketsLabel(tickets.partySize))").post()
    }

    private func refs(_ ids: [String]) -> [EntityRef] {
        ids.compactMap { id in (layout.first { $0.bareId == id } ?? seatsSeen[id]).map { EntityRef(id: $0.id) } }
    }

    private func release(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        _ = try? await host.client.run(ReleaseSpotsMutation(variables: .init(
            session: EntityRef(id: sessionId), holderKey: holderKey, spots: refs(ids)
        )))
    }

    /// A ticket for each seat in the pick, and the ones it added taken back
    /// when it shrinks: a pair swapped for one seat, or let go, leaves the
    /// order as the buyer had it.
    private func fitTicketsToPick() {
        guard !picksMany else { return }
        var next = tickets
        if seatDriven, let ticketQuote {
            // A hand-off's quote: the first seats take its bands in turn.
            next = next.quotedForSeats(heldSeatIds.count, quote: ticketQuote)
            ticketsAddedForPick = [:]
        } else if seatDriven {
            // Every seat is a ticket and every ticket a seat.
            next.matchParty(toSeats: heldSeatIds.count, added: &ticketsAddedForPick)
        } else {
            next.fitParty(toSeats: heldSeatIds.count, added: &ticketsAddedForPick)
        }
        fittingTickets = true
        tickets = next
        fittingTickets = false
    }

    /// A seat for each ticket no more: a party cut below its pick lets the
    /// companion seat go and keeps the wheelchair space.
    private func fitPickToParty() {
        let kept = SeatLayout.trimmed(heldSeatIds, in: layout, to: placesCount)
        let dropped = heldSeatIds.filter { !kept.contains($0) }
        if !dropped.isEmpty {
            let refs = refs(dropped)
            heldSeatIds = kept
            let client = host.client, session = EntityRef(id: sessionId), key = holderKey
            Task {
                _ = try? await client.run(ReleaseSpotsMutation(variables: .init(session: session, holderKey: key, spots: refs)))
            }
        }
        updateLayout()
    }

    /// A multi-seat pick's tap — an addition to a booking, or a seat-driven
    /// pick: pick one more seat — or a companion seat with its wheelchair
    /// space — or let a picked one go, with any companion seat that was only
    /// the buyer's beside it. The rest of the pick stays. A seat-driven pick
    /// brings a ticket with each seat and takes it away with it. The map
    /// shows the tap at once; its hold follows (``runSeatTap(_:)``).
    private func togglePickedSeat(_ seat: Seat) async {
        guard let tap = SeatLayout.tap(seat, in: layout, held: heldSeatIds) else { return }
        let before = heldSeatIds
        let cap = picksMany ? seatCap : maxSeats
        switch tap {
        case .release(let ids):
            seatTapCount += 1
            heldSeatIds.removeAll(where: ids.contains)
            heldHere.subtract(ids)
            fitTicketsToPick()
            updateLayout()
            Self.count(ids, into: &pendingReleaseIds)
            await runSeatTap { await self.release(ids) } after: { Self.uncount(ids, from: &self.pendingReleaseIds) }
        case .hold(let tapped, _):
            // Adding never lets another picked seat go. A companion joining
            // its picked space holds the space again with it, so the pair's
            // holds lapse together.
            let ids = tapped.filter { !before.contains($0) || seat.pairedSpaceIds.contains($0) }
            let added = ids.filter { !before.contains($0) }
            guard before.count + added.count <= cap else {
                seatMessage = cap < 1
                    ? L10n.string("manage.update.noSeatsLeft", table: .bookings)
                    : String(format: L10n.string("showtimes.maxPerOrder %lld"), cap)
                return
            }
            seatTapCount += 1
            let tap = seatTapCount
            heldSeatIds = before + added
            fitTicketsToPick()
            updateLayout()
            let generation = pickGeneration
            Self.count(added, into: &pendingSeatIds)
            await runSeatTap {
                await self.settlePickedHold(seat, ids: ids, added: added, before: before, tap: tap, generation: generation)
            } after: { Self.uncount(added, from: &self.pendingSeatIds) }
        }
    }

    /// The hold behind a multi-seat pick's tap the map already shows.
    private func settlePickedHold(_ seat: Seat, ids: [String], added: [String], before: [String], tap: Int, generation: Int) async {
        do {
            let result = try await host.client.run(HoldSpotsMutation(variables: .init(
                session: EntityRef(id: sessionId), spots: refs(ids), holderKey: holderKey,
                admissionToken: picksMany ? nil : admissionToken
            ))).holdSpots
            let held = Set(result.heldSpots.map { SpotIds.bare($0.id.rawValue) })
            if generation != pickGeneration {
                // The pick closed while this hold was on its way: let go
                // what it newly held, never a hold made elsewhere.
                await release(added.filter(held.contains))
                return
            }
            // A turn that ran out while picking: the hold was refused, and
            // the screen goes back to the line.
            if !picksMany, admissionLapsed {
                await unpick(ids, held: held, before: before, tap: tap, releasing: [])
                seatMessage = result.errors.combinedMessage
                rejoinIfAdmissionLapsed()
                return
            }
            if ids.allSatisfy(held.contains) {
                if !picksMany { seatHoldExpiresAt = result.expiresAt?.date ?? seatHoldExpiresAt }
                heldHere.formUnion(added)
                if added.count > 1, let pick = seatsLabel(pickedSeats.filter { added.contains($0.bareId) }.map(\.label)) {
                    AccessibilityNotification.Announcement(pick).post()
                }
                return
            }
            // Half a pair is no pick: what was newly held goes back; a
            // picked space that came back lost is gone from the pick.
            await unpick(ids, held: held, before: before, tap: tap, releasing: [])
            heldHere = heldHere.filter(heldSeatIds.contains)
            let lost = ids.first { !held.contains($0) } ?? seat.bareId
            if lost != seat.bareId {
                seatMessage = String(format: L10n.string("showtimes.spaceTaken %@"), seat.label)
            } else {
                seatMessage = result.errors.combinedMessage
                    ?? String(format: L10n.string("showtimes.seatTaken %@"), seat.label)
            }
            announceSeatMessage()
        } catch {
            if generation != pickGeneration { return }
            await unpick(ids, held: [], before: before, tap: tap, releasing: [])
            heldHere = heldHere.filter(heldSeatIds.contains)
            seatMessage = error.userFacingMessage
            announceSeatMessage()
            if !picksMany { rejoinIfAdmissionLapsed() }
        }
        await loadSeats(seatedSections)
        fitTicketsToPick()
    }
    // MARK: Seat-driven tickets

    /// Whether a seat is the buyer's to pick: free, or already in the pick —
    /// the web `SpotMapModel`'s `#freeForBuyer`.
    private var freeForBuyer: (Seat) -> Bool {
        { $0.state == .available || $0.state == .selected }
    }

    /// The seat a ticket type's + picks: the best in the house for the first
    /// ticket, then the best beside the party (and any seats the buyer
    /// already owns). Nil when nothing is free.
    var nextSeatForParty: String? {
        let owned = layout.filter { $0.state == .owned }.map(\.bareId)
        if heldSeatIds.isEmpty, owned.isEmpty {
            return BestAvailable.seats(layout, count: 1, stage: stage, isFree: freeForBuyer).first
        }
        return BestAvailable.beside(layout, party: heldSeatIds + owned, stage: stage, isFree: freeForBuyer)
    }

    /// While a hand-off's quote waits for its seats, what they will be:
    /// "Your first 3 seats: 2× Adult, 1× Student & senior", said under the
    /// ticket types, which read 0 until seats are picked. Nil once every
    /// quoted seat is picked, or without a quote.
    public var ticketQuoteNote: String? {
        guard seatDriven, let ticketQuote, heldSeatIds.count < ticketQuote.count,
              let bands = ticketBandSummary(tickets.quotedForSeats(ticketQuote.count, quote: ticketQuote))
        else { return nil }
        return L10n.string("showtimes.seatQuote \(ticketQuote.count) \(bands)")
    }

    /// Whether a ticket type's + has a seat to pick.
    public var canAddSeatTicket: Bool {
        seatDriven && !isHolding && nextSeatForParty != nil
    }

    /// The best `count` of the seats in the pick, for a party getting
    /// smaller — the web's `bestAvailable(count, {among})`. Its wheelchair
    /// spaces stay first (they are why the order was placed), then a
    /// companion seat only beside a space it keeps; the search hands out
    /// neither.
    func keptSeats(_ count: Int) -> [String] {
        let target = min(count, maxSeats)
        guard target > 0 else { return [] }
        let party = layout.filter { heldSeatIds.contains($0.bareId) }
        let owned = Set(layout.filter(\.owned).map(\.bareId))
        var kept: [String] = []
        for seat in party where kept.count < target && seat.wheelchair {
            kept.append(seat.bareId)
        }
        for seat in party where kept.count < target && seat.kind == "companion" {
            if !seat.isPairedCompanion || seat.pairedSpaceIds.contains(where: { kept.contains($0) || owned.contains($0) }) {
                kept.append(seat.bareId)
            }
        }
        let within = Set(heldSeatIds), free = freeForBuyer
        return kept + BestAvailable.seats(layout, count: target - kept.count, stage: stage) {
            within.contains($0.bareId) && free($0)
        }
    }

    /// A ticket type's + on a seat-driven pick: one more seat, held, with a
    /// `type` ticket for it — see `nextSeatForParty`.
    public func addSeatTicket(_ type: TicketType) async {
        guard seatDriven, !isHolding, phase == .choosing else { return }
        // The buyer's own + ends a hand-off's quote; the tickets it came
        // to stay as they are.
        ticketQuote = nil
        guard heldSeatIds.count < maxSeats else {
            seatMessage = String(format: L10n.string("showtimes.maxPerOrder %lld"), maxSeats)
            return
        }
        guard let next = nextSeatForParty else { return }
        seatMessage = nil
        isHolding = true
        defer { isHolding = false }
        let label = (layout.first { $0.bareId == next })?.label ?? next
        do {
            let result = try await host.client.run(HoldSpotsMutation(variables: .init(
                session: EntityRef(id: sessionId), spots: refs([next]), holderKey: holderKey,
                admissionToken: admissionToken
            ))).holdSpots
            if admissionLapsed {
                seatMessage = result.errors.combinedMessage
                rejoinIfAdmissionLapsed()
                return
            }
            if result.heldSpots.contains(where: { SpotIds.bare($0.id.rawValue) == next }) {
                seatHoldExpiresAt = result.expiresAt?.date ?? seatHoldExpiresAt
                heldSeatIds.append(next)
                heldHere.insert(next)
                // The new ticket is the type tapped, not the first picked.
                var tickets = tickets
                tickets.increment(type)
                fittingTickets = true
                self.tickets = tickets
                fittingTickets = false
                fitTicketsToPick()
                updateLayout()
                if let pick = seatsLabel([label]) { AccessibilityNotification.Announcement(pick).post() }
                return
            }
            seatMessage = result.errors.combinedMessage
                ?? String(format: L10n.string("showtimes.seatTaken %@"), label)
        } catch {
            seatMessage = error.userFacingMessage
            rejoinIfAdmissionLapsed()
        }
        await loadSeats(seatedSections)
        fitTicketsToPick()
    }

    /// A ticket type's − on a seat-driven pick: one fewer `type` ticket, and
    /// the seat at the edge of the party let go — the rest keep the best of
    /// the seats they have (`keptSeats`).
    public func removeSeatTicket(_ type: TicketType) async {
        guard seatDriven, !isHolding, phase == .choosing, tickets.quantity(type) > 0 else { return }
        ticketQuote = nil
        seatMessage = nil
        let target = min(heldSeatIds.count, tickets.partySize - 1)
        let kept = target < heldSeatIds.count ? keptSeats(target) : heldSeatIds
        let dropped = heldSeatIds.filter { !kept.contains($0) }
        isHolding = true
        defer { isHolding = false }
        // The pick shrinks before the party does, so the party's own trim
        // (`fitPickToParty`) finds nothing left to let go.
        heldSeatIds = heldSeatIds.filter(kept.contains)
        heldHere.subtract(dropped)
        var tickets = tickets
        tickets.decrement(type)
        fittingTickets = true
        self.tickets = tickets
        fittingTickets = false
        updateLayout()
        await release(dropped)
    }

    /// Lets every picked seat go — the selection bar's Clear — and
    /// on a seat-driven pick, the tickets with them.
    public func clearSeats() async {
        guard !isHolding, phase == .choosing, !heldSeatIds.isEmpty else { return }
        let ids = heldSeatIds
        isHolding = true
        defer { isHolding = false }
        seatMessage = nil
        heldSeatIds = []
        heldHere.subtract(ids)
        fitTicketsToPick()
        updateLayout()
        await release(ids)
    }

    /// Lets one picked seat go — a staged row's undo.
    func releasePickedSeat(_ seat: Seat) async {
        guard heldSeatIds.contains(seat.bareId) else { return }
        await togglePickedSeat(seat)
    }

    /// Whether an addition's ticket + has a seat to pick: room under the
    /// cap, and a free seat beside the party.
    var canPickSeatBeside: Bool {
        picksMany && !isHolding && heldSeatIds.count < seatCap && nextSeatForParty != nil
    }

    /// An addition's ticket +: picks and holds the best free seat beside the
    /// party (its own seats and those picked), as a new booking's + does.
    /// Returns the seat once it is held; nil when none was free or the hold
    /// was refused.
    func pickSeatBeside() async -> Seat? {
        guard canPickSeatBeside, let next = nextSeatForParty,
              let seat = layout.first(where: { $0.bareId == next }) else { return nil }
        await toggleSeat(seat)
        return heldSeatIds.contains(next) ? pickedSeats.first { $0.bareId == next } : nil
    }

    /// The picked seat an addition's ticket − lets go: the one at the
    /// party's edge, the rest keeping the best of the seats they have.
    var seatAtEdge: Seat? {
        guard picksMany, !heldSeatIds.isEmpty else { return nil }
        let kept = keptSeats(heldSeatIds.count - 1)
        let dropped = heldSeatIds.last { !kept.contains($0) } ?? heldSeatIds.last
        return pickedSeats.first { $0.bareId == dropped }
    }

    /// The picked seats were sold to the booking: nothing to let go of.
    func forgetPickedSeats() {
        heldSeatIds = []
        heldHere = []
        updateLayout()
    }

    private func updateLayout() {
        layout = SeatLayout.resolving(layout, held: heldSeatIds, maxSeats: maxSeats)
    }

    // MARK: Party

    /// Whether "Add a guest" can add one more person — see
    /// `BookingParty.canAdd`.
    public var canAddPartyGuest: Bool {
        phase == .choosing && offersPartyGuests
    }

    /// Whether this booking takes guests at all, whatever is happening now:
    /// what keeps "Who's coming" and its "Bring a guest" on screen while the
    /// booking is being made (Bring a guest then waits, disabled), rather
    /// than turning the list into the "Who's attending" picker mid-submit.
    public var offersPartyGuests: Bool {
        guard let detail else { return false }
        return BookingParty.canAdd(
            participantsMode: detail.participantsMode,
            sellsTickets: detail.sellsTickets,
            joinsWaitlist: joinsWaitlist,
            signedIn: host.isSignedIn,
            familyMemberSelected: selectedFamilyMember != nil,
            size: party.size
        )
    }

    /// Whether the booking lists its people ("Who's coming"): a class with a
    /// seat each, or one the buyer can bring guests to. A ticket order
    /// counts its people on the steppers instead, and a waitlist join books
    /// one place.
    public var showsPartyList: Bool {
        guard let detail, !detail.sellsTickets, !joinsWaitlist else { return false }
        return partySeated || offersPartyGuests || party.size > 1
    }

    /// Every person in the party picks a seat on the map.
    public var partySeated: Bool {
        guard let detail else { return false }
        return picksPairs && !picksMany && detail.requiresSeat && !detail.sellsTickets
    }

    /// Every guest has what the business asks for.
    public var partyComplete: Bool {
        party.isComplete(detail?.guestDetails ?? .name)
    }

    /// What stops this guest being booked, or nil.
    public func partyProblem(_ guest: PartyGuest) -> BookingParty.Problem? {
        BookingParty.problem(guest, requirement: detail?.guestDetails ?? .name)
    }

    public func setGuestName(_ name: String, for id: String) {
        party.setName(name, for: id)
    }

    public func setGuestEmail(_ email: String, for id: String) {
        party.setEmail(email, for: id)
    }

    /// Adds a guest to the booking. On a seat map they get the best free
    /// seat beside the party, which a tap on the map moves.
    public func addPartyGuest() async {
        guard canAddPartyGuest else { return }
        party.add()
        guard partySeated, !isHolding, let next = nextSeatForParty,
              let seat = layout.first(where: { $0.bareId == next }) else { return }
        await togglePickedSeat(seat)
    }

    /// Takes a guest off the booking, and gives their seat back. Answers who
    /// left and the seat they sat in, for Undo (`restorePartyGuest`), or nil
    /// when nobody was taken off.
    @discardableResult
    public func removePartyGuest(_ id: String) async -> RemovedPartyGuest? {
        // Not while a seat is on its way: its hold would put the seat back.
        guard phase == .choosing, !isHolding,
              let index = party.guests.firstIndex(where: { $0.id == id }) else { return nil }
        let guest = party.guests[index]
        let row = index + 1
        let spot = row < partySpots.count ? partySpots[row] : nil
        // The row leaves with its seat, so the rows after it keep theirs.
        if row < partySpots.count { partySpots.remove(at: row) }
        let releasing = spot.flatMap { heldSeatIds.contains($0) ? $0 : nil }
        if let releasing {
            heldSeatIds.removeAll { $0 == releasing }
            heldHere.remove(releasing)
        }
        party.remove(id)
        let removed = RemovedPartyGuest(guest: guest, spot: spot)
        guard let releasing else { return removed }
        isHolding = true
        defer { isHolding = false }
        updateLayout()
        await release([releasing])
        return removed
    }

    /// Undo for `removePartyGuest`: puts the guest back as a new row with
    /// their name and email, in the seat they let go of if it is still free,
    /// else the best free seat beside the party. Does nothing when the order
    /// has no room for another guest — the web's `#restorePartyGuest`.
    public func restorePartyGuest(_ removed: RemovedPartyGuest) async {
        guard canAddPartyGuest else { return }
        let id = party.add()
        party.setName(removed.guest.name, for: id)
        party.setEmail(removed.guest.email, for: id)
        guard partySeated, !isHolding else { return }
        let own = removed.spot.flatMap { spot in
            layout.first { $0.bareId == spot && $0.state == .available }
        }
        guard let seat = own ?? nextSeatForParty.flatMap({ next in layout.first { $0.bareId == next } }) else { return }
        await togglePickedSeat(seat)
    }

    /// Lets one row's seat go, so the next tap on the map is that row's.
    public func releasePartySpot(_ id: String) async {
        guard !isHolding, phase == .choosing, heldSeatIds.contains(id),
              let seat = layout.first(where: { $0.bareId == id }) ?? seatsSeen[id] else { return }
        await togglePickedSeat(seat)
    }

    /// A picked seat's label ("12", "C7"), by bare id.
    public func seatLabel(_ id: String) -> String? {
        (layout.first { $0.bareId == id } ?? seatsSeen[id])?.label
    }

    private func syncPartySpots() {
        guard partySeated else {
            if !partySpots.isEmpty { partySpots = [] }
            return
        }
        let next = BookingParty.assignSpots(previous: partySpots, selected: heldSeatIds, rows: party.size)
        if next != partySpots { partySpots = next }
    }

    // MARK: Steps

    /// Whether the booking has anything to choose before paying — tickets to
    /// count, a seat to pick, a family member to book for, or a form to fill
    /// in. With choices, Continue stacks the checkout over the "Your
    /// booking" sheet; without, that sheet holds payment itself. Guests don't
    /// add a step: adding one mid-way never moves payment to another sheet.
    /// The web's `hasBookingDetailsStep`.
    public var hasBookingChoices: Bool {
        guard let detail else { return false }
        let joining = !joinsWaitlist
        if joining, detail.sellsTickets { return true }
        if joining, !detail.sections.isEmpty { return true }
        if !detail.familyMembers.isEmpty { return true }
        // The email opt-in sits with the payment, and a section header on
        // its own asks nothing.
        return form.visibleBlocks.contains { block in
            switch block.kind {
            case .emailMarketing, .sectionHeader: false
            default: true
            }
        }
    }

    /// Whether payment is its own stacked checkout: a booking with choices to
    /// make first (``hasBookingChoices``) that has something to pay. A free
    /// session's checkout would have no way to pay in it, so it books from
    /// the "Your booking" sheet instead, whose button then says what it does
    /// ("Book", or "Get tickets"). The web's `hasCheckoutStep`.
    public var hasCheckoutStep: Bool {
        hasBookingChoices && detail?.isFree != true
    }

    /// The "Your booking" sheet's choices are made: who the place is for,
    /// every guest's details, and the form.
    public var choicesReady: Bool {
        attendeeReady && partyComplete && form.isComplete
    }

    /// Paying on the "Your booking" sheet itself holds the places as it
    /// opens, on a capped session with money to pay — as Continue does on
    /// the way to a stacked checkout. Latched per party size: switching
    /// between a pass and the card must not hold again (every hold counts
    /// against the address's hold limit), but a guest joining or leaving
    /// does — the hold has to cover everyone Pay charges for. Android's
    /// `retakePlaces`, the web's `heldInline`.
    @ObservationIgnored private var heldForInlinePay = 0

    public func holdPlacesForInlinePay() async {
        // Never on the kept answer's count: it waits for the fresh read, as
        // Android's `holdsInline` does.
        guard loadedFresh, phase == .choosing, let detail, detail.holdsPlaces,
              !joinsWaitlist, !detail.requiresSeat, !placeHold.holding else { return }
        let due = spendingCreditId == nil ? subtotal : creditAmountDue
        guard due > 0 else { return }
        let places = placesCount
        guard heldForInlinePay != places else { return }
        heldForInlinePay = places
        _ = await placeHold.take(places)
        // The party changed while that hold was on its way: hold for it.
        if placesCount != places { await holdPlacesForInlinePay() }
    }

    /// The seats to let go when a multi-seat pick is left: only the picks it
    /// held itself (`heldHere`, bare ids), never another hold under the key.
    nonisolated static func picksToRelease(_ picked: [Seat], heldHere: Set<String>) -> [ID] {
        picked.filter { heldHere.contains($0.bareId) }.map(\.id)
    }

    /// Lets the held seat go when the buyer leaves without buying — for a
    /// multi-seat pick (an addition to a booking), only the seats it held.
    public func releaseHolds() {
        // A seat tap still queued is dropped rather than held after this.
        seatTapGeneration += 1
        if picksMany {
            // A hold still on its way back lets itself go (`pickGeneration`).
            pickGeneration += 1
            let spots = Self.picksToRelease(pickedSeats, heldHere: heldHere)
            heldHere = []
            guard !heldSeatIds.isEmpty else { return }
            heldSeatIds = []
            updateLayout()
            guard !spots.isEmpty else { return }
            let client = host.client, session = EntityRef(id: sessionId), key = holderKey
            Task {
                _ = try? await client.run(ReleaseSpotsMutation(variables: .init(
                    session: session, holderKey: key, spots: spots.map { EntityRef(id: $0) }
                )))
            }
            return
        }
        guard phase != .booked else { return }
        // The places Continue held go back on sale now, not when the hold
        // lapses. Only a capped session holds any.
        if detail?.holdsPlaces == true { placeHold.release() }
        soldOutAtPay = false
        guard !heldSeatIds.isEmpty || seatTapWork != nil else { return }
        let client = host.client, session = EntityRef(id: sessionId), key = holderKey
        heldSeatIds = []
        // After a tap's hold already on its way, so that hold is let go too.
        let inFlight = seatTapWork
        Task {
            await inFlight?.value
            _ = try? await client.run(ReleaseSpotsMutation(variables: .init(session: session, holderKey: key, spots: nil)))
        }
    }

    // MARK: Checkout

    // MARK: Attendee

    /// The viewer already holds a place of their own on this session.
    public var hasOwnPlace: Bool {
        detail?.hasOwnPlace ?? false
    }

    /// A guest can be booked while registration is open to individuals and the
    /// session isn't self-only — on a full session, only onto its waitlist.
    public var canAddGuest: Bool {
        detail?.canAddGuest ?? false
    }

    /// The web's participant rules: a guest-only session books guests; once
    /// the viewer has a place, a `both` session books a guest; family members
    /// can always be picked (an ineligible one is shown but blocks booking).
    public var attendeeOptions: [Attendee] {
        detail?.attendeeOptions ?? [.myself]
    }

    public var selectedFamilyMember: FamilyMember? {
        guard case .familyMember(let id) = attendee else { return nil }
        return detail?.familyMembers.first { $0.id == id }
    }

    var attendeeReady: Bool {
        guard attendeeOptions.contains(attendee) else { return false }
        switch attendee {
        case .myself: return true
        case .familyMember: return selectedFamilyMember?.eligible == true
        case .guest: return Self.guestReady(
            name: guestName,
            email: guestEmail,
            emailOptional: showsPartyList,
            requirement: detail?.guestDetails ?? .name
        )
        }
    }

    /// Whether the one person booked instead of the buyer has what the
    /// booking needs. On the party list their email is optional — until one
    /// is typed, the confirmation goes to the buyer — unless the business
    /// asks every guest for one; a name is then what names the place.
    /// Elsewhere the guest's own address is what books them.
    nonisolated static func guestReady(
        name: String,
        email: String,
        emailOptional: Bool,
        requirement: GuestDetailsRequirement
    ) -> Bool {
        guard emailOptional else { return isEmail(email) }
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty { return isEmail(email) && name.nilIfBlank != nil }
        return requirement != .nameAndEmail && name.nilIfBlank != nil
    }

    nonisolated static func isEmail(_ value: String) -> Bool {
        value.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
    }

    var participantInput: ParticipantInput {
        switch attendee {
        case .myself: .myself
        case .familyMember(let id): ParticipantInput(familyMember: id)
        case .guest: ParticipantInput(guest: .init(name: guestName.nilIfBlank, email: guestEmail.nilIfBlank))
        }
    }

    /// A full session with a waitlist takes waitlist joins instead of
    /// bookings, except for an offer, which is accepted, and for the viewer's
    /// own second place, which is a guest.
    public var joinsWaitlist: Bool {
        detail?.joinsWaitlist(for: attendee, soldOutAtPay: soldOutAtPay) ?? false
    }

    /// The buyer's memberships here on hold on this session's day, as the
    /// payment list leads with them: none on a waitlist join, which pays
    /// nothing, or with nothing to charge — the web's `heldMembershipItems`.
    public var shownHeldMemberships: [HeldBookingMembership] {
        guard let detail, !joinsWaitlist, subtotal > 0 else { return [] }
        return detail.heldMemberships
    }

    /// Pay last found this session sold out, until the buyer leaves.
    public private(set) var soldOutAtPay = false

    /// The way on from a lost hold, which Pay turns into.
    public enum LostHoldAction: Equatable, Sendable {
        /// Back to the choices, the order lowered to what is left.
        case changeOrder
        /// Back to the session.
        case close
    }

    /// The hold was lost under the buyer: nothing on the checkout can be
    /// completed. Not when the session sold out and takes a waitlist — the
    /// checkout turns into joining it, and Pay into Join waitlist.
    public var holdLost: Bool {
        placeHold.lost && !(placeHold.ending == .soldOut && joinsWaitlist)
    }

    /// What Pay becomes once the hold is lost, or nil while it is Pay.
    public var lostHoldAction: LostHoldAction? {
        guard holdLost else { return nil }
        return placeHold.ending == .fewerLeft && tickets.sellsTicketTypes ? .changeOrder : .close
    }

    /// A pass or membership spends its `creditCost` for every place in the
    /// party — what the server debits — so it is offered only while it holds
    /// enough for all of them; an unlimited pass only for a party of one, in
    /// a class that starts before it expires.
    public var creditOptions: [BookingCreditOption] {
        guard let detail else { return [] }
        let units = max(1, placesCount)
        return BookingCreditOption.offered(detail.creditOptions, units: units, startsAt: detail.startAt)
    }

    /// The passes to buy and book with, while one holds enough for the whole
    /// party. Never on a waitlist join (nothing is paid yet) or for a guest
    /// buyer, who has no account to keep the pass in.
    public var buyablePasses: [BuyablePass] {
        guard let detail, !joinsWaitlist, !checksOutAsGuest else { return [] }
        let units = max(1, placesCount)
        return detail.buyablePasses.filter { $0.covers(units: units) }
    }

    /// The pass being bought with this booking, while it is still offered.
    public var buyingPass: BuyablePass? {
        buyablePasses.first { $0.id == buyPassId }
    }

    /// What the pass being bought spends on this booking: its credit cost for
    /// every place, the same count its checkout redeems.
    public var buyingPassCreditsUsed: Int {
        guard let pass = buyingPass else { return 0 }
        return pass.creditCost * max(1, placesCount)
    }

    /// What one place costs, as the way it is paid counts it.
    public enum PlaceCost: Equatable, Sendable {
        /// Credits off the pass or membership paying — held, or bought with
        /// this booking.
        case credits(Int)
        /// An unlimited membership: nothing more to count.
        case included
        /// The class's price, by card.
        case money(Int)
    }

    /// What the party's `place`th place costs (1 is the first row's), for
    /// its row: what it takes off the pass or membership paying — held, or
    /// bought with this booking — while that covers the party up to it
    /// (nothing more on an unlimited one), else the class's price, which the
    /// place is then paid with. Nil for a free class. The web's and
    /// Android's `placeCost`.
    public func placeCost(_ place: Int) -> PlaceCost? {
        guard let detail else { return nil }
        if let option = creditOptions.first(where: { $0.id == spendingCreditId }), option.covers(units: place) {
            return option.creditsRemaining == nil ? .included : .credits(option.creditCost)
        }
        if spendingCreditId == nil, let pass = buyingPass, pass.covers(units: place) {
            return pass.sessionCount == nil ? .included : .credits(pass.creditCost)
        }
        return detail.price > 0 ? .money(detail.price) : nil
    }

    /// What the buyer's own place costs, on their row: credits off the pass
    /// or membership paying for it, held or bought with this booking, else
    /// the class's price.
    public var ownPlaceCost: PlaceCost? { placeCost(1) }

    /// What "Bring a guest" adds: one more place on the pass or membership
    /// paying, held or bought with this booking, while it covers the party
    /// with them in it — else the class's price, which the guest's place is
    /// then paid with. Nil for a free class.
    public var nextPlaceCost: PlaceCost? { placeCost(max(1, placesCount) + 1) }

    /// What the bottom bar's summary says, over its total: how many places
    /// ("1 place", "2 places"), as every client's bar says it — never the
    /// class, which the summary card and the order summary name. Nil before
    /// the session loads.
    public var barCount: String? {
        detail?.placeCountLabel(max(1, placesCount))
    }

    /// Paying by card for the session itself: no credit spent, no pass bought.
    /// The tip, the donation and codes ride only this checkout.
    public var paysByCard: Bool { spendingCreditId == nil && buyingPass == nil }

    /// The gift card the buyer holds here, while it is a way to pay — the
    /// web's filters: never on a waitlist join or a booking paid later (no
    /// money moves), and not beside an applied discount code. A gift card
    /// code applied from the code sheet stands in for it while it is applied
    /// (the row stays, unpicked, so picking it again puts that code aside).
    public var offeredGiftCard: HeldGiftCard? {
        guard let detail, let card = detail.giftCardOption, !joinsWaitlist, !detail.defersPayment else { return nil }
        guard appliedDiscountCode == nil else { return nil }
        return card
    }

    /// The held gift card paying, while it is picked and still offered. It
    /// is spent by its code; the card pays what its balance leaves.
    public var spendingGiftCard: HeldGiftCard? {
        guard paysByCard, let card = offeredGiftCard, card.id == giftCardId else { return nil }
        return card
    }

    /// What the card is charged beside the gift card paying: the order's
    /// total past its balance (a party bigger than it covers). 0 without one.
    public var giftCardRemainder: Int {
        guard let card = spendingGiftCard else { return 0 }
        return card.split(total: totalBeforeGiftCard).remainder
    }

    /// What the order comes to in money, whichever way is picked: what Pay
    /// charges while money pays, else the party at the class's price.
    private var totalBeforeGiftCard: Int { paysByCard ? orderTotal : subtotal }

    /// What the gift card the order spends takes off it: the code applied
    /// from its sheet, as the quote credits it, else the held card while it
    /// pays. 0 without one, or while a pass or credit pays.
    public var giftCardCredit: Int {
        guard buyingPass == nil, spendingCreditId == nil else { return 0 }
        if appliedGiftCardCode != nil { return appliedGiftCardAmount ?? 0 }
        guard let card = spendingGiftCard else { return 0 }
        return card.split(total: totalBeforeGiftCard).covered
    }

    /// The gift card row's line: its last four and balance, or — short of
    /// the order — what it pays and what the card takes.
    public func giftCardDetail(money: (Int) -> String) -> String? {
        guard let card = offeredGiftCard else { return nil }
        return card.payDetail(total: totalBeforeGiftCard, money: money)
    }

    /// The gift card code the order spends: the one applied from the code
    /// sheet, else the held card's while it pays.
    var checkoutGiftCardCode: String? {
        appliedGiftCardCode ?? spendingGiftCard?.code
    }

    /// The business takes payments in test mode (every demo business): the
    /// Payment section offers test cards instead of a card form.
    public var isTestMode: Bool { TestCard.isTestMode(publishableKey: detail?.stripePublishableKey) }

    /// The test card Pay uses in test mode — for the booking, or for a pass
    /// bought with it.
    public var testCard: TestCard = .success

    public var subtotal: Int {
        guard let detail else { return 0 }
        // A class charges its price for every person in the party.
        guard tickets.sellsTicketTypes else { return detail.price * party.size }
        return tickets.subtotal(sessionPrice: detail.price)
    }

    public var tipAmount: Int? {
        guard detail?.acceptsTips == true, paysByCard, tipPercent > 0 else { return nil }
        return subtotal * tipPercent / 100
    }

    /// Whether to ask for a donation: the activity takes them, and the buyer
    /// is paying by card now (the web also offers it beside a pass; here, like
    /// the tip, it rides the card checkout).
    public var showsDonation: Bool {
        detail?.acceptsDonations == true && paysByCard && !joinsWaitlist
    }

    /// The typed donation in cents, or nil when none is asked for or typed.
    public var donationAmount: Int? {
        guard showsDonation, let cents = Money.subunits(typed: donationText), cents > 0 else { return nil }
        return cents
    }

    public var seatReady: Bool {
        guard let detail, detail.requiresSeat, !joinsWaitlist else { return true }
        let party = max(1, placesCount)
        // Every ticket needs a seat with nowhere else to stand; everyone in
        // a class's party needs a seat of their own.
        if detail.seatsEveryTicket || !tickets.sellsTicketTypes { return heldSeatIds.count == party }
        return !heldSeatIds.isEmpty && heldSeatIds.count <= party
    }

    /// Seats still to pick before every ticket has one, on a map with no
    /// general-admission pool; 0 elsewhere.
    public var seatsStillNeeded: Int {
        guard let detail, detail.seatsEveryTicket, !joinsWaitlist else { return 0 }
        return max(0, max(1, tickets.partySize) - heldSeatIds.count)
    }

    public var canSubmit: Bool {
        // The kept answer's pass may be spent by now: Pay waits for the fresh read.
        guard loadedFresh, let detail, phase == .choosing, detail.registrationOpen else { return false }
        if inWaitingRoom { return false }
        if holdLost { return false }
        if detail.soldOut && !joinsWaitlist { return false }
        if detail.ticketTypes.isEmpty == false && tickets.partySize == 0 { return false }
        return seatReady && attendeeReady && partyComplete && form.isComplete && !isHolding
            && ageRuleReady
            && (!checksOutAsGuest || guest?.isComplete == true)
    }

    /// The door's age rule is ticked, or the checkout asks none: until it is,
    /// Pay looks and is disabled, as it does for any other required box.
    public var ageRuleReady: Bool { ageRuleMinimum == nil || ageRuleAccepted }

    /// The picked pass or membership, while it still covers the party — what
    /// the checkout sends as `useEntitlement`.
    var spendingCreditId: ID? {
        creditOptions.contains(where: { $0.id == creditId }) ? creditId : nil
    }

    /// Per-ticket fees the picked pass or membership leaves to money — the
    /// web's `SessionSheetModel.passFeeCents`. `0` unless a credit is picked.
    public var passFeeCents: Int {
        spendingCreditId == nil ? 0 : tickets.feeOnEntitlement
    }

    /// The server's quote for what is picked now, priced with the same credit.
    private var currentPreview: PreviewSessionCheckoutQuery.Data.Preview? {
        previewCreditId == spendingCreditId ? preview : nil
    }

    /// The server's quote. On a pass or membership it is shown when the pass
    /// leaves money to pay: the preview is then priced with the pass, so its
    /// tax is the fee's and its total is what the card pays. The server's
    /// answer decides, not `passFeeCents`, which only knows the ticket types.
    ///
    /// `subtotal` is the server's: the order before tax, which at a business
    /// whose prices include tax is the price with its tax taken out. The
    /// summary prints the class at it, as the web does, so the rows below it
    /// add up to the total.
    public var previewTotals: (subtotal: Int, tax: Int, taxLines: [CheckoutTaxLine], tip: Int, donation: Int, discount: Int, total: Int)? {
        // Buying a pass: Pay charges the pass, as its own quote prices it.
        if let pass = buyingPass {
            guard let quote = passQuote, passQuoteId == pass.id else { return nil }
            return (quote.subtotal, quote.taxTotal, quote.taxBreakdown ?? [], 0, 0, quote.discountTotal, quote.total)
        }
        guard let preview = currentPreview else { return nil }
        if spendingCreditId != nil, preview.total <= 0 { return nil }
        return (preview.subtotal, preview.taxTotal, preview.taxBreakdown ?? [], preview.tipTotal, preview.donationTotal ?? 0, preview.discountTotal, preview.total)
    }

    /// What the order comes to before a gift card pays any of it: the
    /// server's quote once it lands (tax, discount and tip in), else the
    /// list price — or, on a pass or membership, what it leaves to the card.
    /// The quote's `total` never takes a gift card off: its `applied` says
    /// what the card covers.
    public var orderTotal: Int {
        if let pass = buyingPass { return previewTotals?.total ?? pass.effectivePrice }
        if spendingCreditId != nil { return creditAmountDue }
        return previewTotals?.total ?? subtotal + (tipAmount ?? 0) + (donationAmount ?? 0)
    }

    /// What the card is charged, as the checkout's summary totals it: the
    /// order past what a gift card pays (the web's amount due).
    public var amountDue: Int { max(0, orderTotal - giftCardCredit) }

    /// A gift card pays the whole order: the checkout reads as a free one
    /// does (nothing due, no card form, Book), except that what is due says
    /// $0.00 under the gift card line rather than "Free".
    public var giftCardPaysInFull: Bool { giftCardCredit > 0 && amountDue == 0 }

    /// The picker's own total under its Continue: the order at list price
    /// ("1 ticket · $47.50"), as the web's picker footer reads it. Never the
    /// server's quote: that is the checkout's, tax in, and it outlives the
    /// checkout sheet — read here, going back from checkout turned the
    /// picker's $47.50 into the checkout's $54.62 for the same ticket.
    public var pickerTotal: Int {
        if let pass = buyingPass { return pass.effectivePrice }
        if spendingCreditId != nil { return passFeeCents }
        return subtotal
    }

    /// What a pass or membership checkout charges: the server's quote once it
    /// lands, and the fee alone until then (the web's amount due).
    public var creditAmountDue: Int {
        currentPreview?.total ?? passFeeCents
    }

    /// The minimum age the checkout asks the buyer to confirm, or nil when
    /// the session sets none — then no checkbox is drawn. A
    /// waitlist join is not a checkout and isn't asked.
    public var ageRuleMinimum: Int? {
        guard !joinsWaitlist else { return nil }
        return detail?.admissionAge.minimumAge
    }

    /// "19+ · Photo ID required at the door", above the checkbox; nil
    /// when the session sets no rule.
    public var ageRulePrompt: String? {
        ageRuleMinimum.map { L10n.Admission.prompt(age: $0) }
    }

    /// The checkbox's words: the buyer alone, or everyone in a party of two
    /// or more.
    public var ageRuleLabel: String? {
        guard let age = ageRuleMinimum else { return nil }
        return L10n.Admission.confirm(age: age, party: placesCount >= 2)
    }

    nonisolated static func isAgeRuleError(_ error: OperationErrorData) -> Bool {
        error.field?.last == "ageRuleAccepted"
    }

    /// `credit` books with a credit the sheet doesn't show yet: the one a
    /// pass bought for this booking just minted.
    func checkoutInput(taxCalculationId: String?, preview: Bool = false, credit: ID? = nil) -> CheckoutInput? {
        guard detail != nil else { return nil }
        let creditId = credit ?? spendingCreditId
        // The guests the buyer brings: one item each, with their own seat,
        // paid the same way as the primary place. The server writes the lot
        // as one booking with an admission per person.
        let seated = partySeated && !partySpots.isEmpty
        let firstIsGuest = attendee == .guest
        let guestItems = party.checkoutGuests.enumerated().map { index, guest in
            CheckoutItemInput(session: SessionItemInput(
                id: sessionId,
                participant: ParticipantInput(guest: preview
                    ? Self.quoted(guest, number: index + 1 + (firstIsGuest ? 1 : 0), requirement: detail?.guestDetails ?? .name)
                    : guest),
                spots: seated ? partySpotId(index + 1).map { [$0] } : nil,
                spotHolderKey: holderKey,
                useEntitlement: creditId
            ))
        }
        let primarySpots: [ID]? = seated && !guestItems.isEmpty
            ? partySpotId(0).map { [$0] }
            : heldSeats.isEmpty ? nil : heldSeats.map(\.id)
        return CheckoutInput(
            items: [CheckoutItemInput(session: SessionItemInput(
                id: sessionId,
                prices: tickets.priceInputs,
                participant: preview && firstIsGuest
                    ? ParticipantInput(guest: Self.quoted(participantInput.guest ?? .init(), number: 1, requirement: detail?.guestDetails ?? .name))
                    : participantInput,
                spots: primarySpots,
                // Every checkout, not only a seated one: general-admission
                // places are held under the same key, and the order takes
                // that hold rather than counting it as somebody else's.
                spotHolderKey: holderKey,
                useEntitlement: creditId
            ))] + guestItems,
            formData: form.formData,
            discountCode: appliedDiscountCode,
            giftCardCode: checkoutGiftCardCode,
            tipAmount: tipAmount,
            donationAmount: donationAmount,
            taxCalculationId: taxCalculationId,
            buyer: checksOutAsGuest ? (preview ? guest?.previewInput : guest?.input) : nil,
            admissionTokens: preview ? nil : admissionToken.map { [$0] },
            // Only the checkout declares it, and only an age-ruled session sends it.
            ageRuleAccepted: preview || ageRuleMinimum == nil ? nil : ageRuleAccepted,
            attribution: preview ? nil : AttributionStore.shared.input()
        )
    }

    /// Stands in for a guest's address on a quote when the business asks for
    /// one and it isn't whole yet. `.invalid` is reserved: it never delivers.
    nonisolated static let quoteGuestEmail = "guest@quote.invalid"

    /// A guest as a quote sends them: one still being typed goes as "Guest
    /// 2", and an address not yet whole is left off, or stood in for under
    /// `nameAndEmail` — names don't change the price, and the server refuses
    /// a guest with nothing the business asks for. Pricing only; the booking
    /// sends what was typed.
    nonisolated static func quoted(
        _ guest: ParticipantInput.Guest,
        number: Int,
        requirement: GuestDetailsRequirement = .name
    ) -> ParticipantInput.Guest {
        ParticipantInput.Guest(
            name: guest.name?.nilIfBlank ?? L10n.string("session.party.guest \(number)"),
            email: guest.email.flatMap { BookingParty.looksLikeEmail($0) ? $0 : nil }
                ?? (requirement == .nameAndEmail ? quoteGuestEmail : nil)
        )
    }

    /// The seat id row `index` of the party sits in, for checkout.
    private func partySpotId(_ index: Int) -> ID? {
        guard index < partySpots.count, let bare = partySpots[index] else { return nil }
        return (layout.first { $0.bareId == bare } ?? seatsSeen[bare])?.id
    }

    // MARK: Holding places

    /// Continue, on the way to checkout. On a capped session the places are
    /// held first, so the buyer who loses the race for the last ones hears
    /// it here, before any card. Seats were held as they were picked; a
    /// waitlist place holds nothing. Only a definite refusal keeps them on
    /// this screen — a hold that doesn't answer lets them through, since
    /// checkout holds again before it charges. True to open the checkout.
    public func continueToCheckout() async -> Bool {
        // The kept answer holds nothing: Continue waits for the fresh read.
        guard loadedFresh, let detail, !placeHold.holding else { return false }
        // A new checkout asks afresh: a tick (or an error) from the last one
        // was about that party, and "I'm 18" doesn't cover a party of four.
        ageRuleAccepted = false
        ageRuleInvalid = false
        guard detail.holdsPlaces, !joinsWaitlist, !detail.requiresSeat else { return true }
        let places = placesCount
        placesAdjusted = false
        if await placeHold.take(places) == .refused {
            // Changed while the hold was on its way: the refusal answers an
            // order that's gone.
            if placesCount != places {
                placeHold.clearRefusal()
            } else {
                fitToPlacesLeft()
            }
            return false
        }
        return true
    }

    /// Fewer places are left than the buyer asked for: when the order is all
    /// one ticket type, lower it to what is left — there is only one way to —
    /// and say so. With several types, which to cut is the buyer's call.
    /// Nothing is held until they continue again.
    private func fitToPlacesLeft() {
        guard let left = placeHold.refusedPlacesLeft, left >= 1 else { return }
        let chosen = tickets.types.filter { tickets.quantity($0) > 0 }
        // A group rate drops only to whole sets. Only ever lower it: never
        // more than the buyer chose.
        guard chosen.count == 1, let type = chosen.first else { return }
        let fitted = type.wholeSets(left)
        guard fitted >= 1, fitted < tickets.quantity(type) else { return }
        var next = tickets
        next.setQuantity(fitted, for: type)
        fittingToPlacesLeft = true
        tickets = next
        fittingToPlacesLeft = false
        placesAdjusted = true
    }

    /// Back from a checkout whose hold was lost to the choices under it —
    /// with the order lowered to what is left when it is all one ticket
    /// type, as a refusal at Continue would have. The caller closes the
    /// checkout.
    public func changeOrder() {
        fitToPlacesLeft()
    }

    // MARK: Waiting room

    /// Whether picking and paying wait behind the session's waiting room: a
    /// high-demand on-sale taking bookings, and the buyer not yet admitted.
    /// The server refuses seats and checkout without the admission, on every
    /// client, so the apps queue exactly as the web does.
    public var inWaitingRoom: Bool {
        guard let detail, detail.highDemand, detail.registrationOpen, !detail.soldOut, phase == .choosing else {
            return false
        }
        switch waitingRoom {
        case .admitted, .notRequired: return false
        case .joining, .waiting, nil: return true
        }
    }

    /// The admission to send with seats and checkout, while it lasts.
    var admissionToken: String? {
        guard case .admitted(let token, let expiresAt) = waitingRoom else { return nil }
        if let expiresAt, expiresAt.isAtOrBefore(Date()) { return nil }
        return token
    }

    /// Waits in the session's waiting room until admitted: enters it for a
    /// socket URL, joins the line over the socket, and takes the room's
    /// updates as they come. A dropped socket reconnects with the same ticket,
    /// so the place is kept; cancelling the task (the screen going away)
    /// closes the socket, and the place lapses on its own.
    public func waitInLine() async {
        var attempt = 0
        while inWaitingRoom, !Task.isCancelled {
            if waitingRoom == nil { waitingRoom = .joining }
            do {
                let entered = try await host.client.run(EnterWaitingRoomMutation(variables: .init(
                    session: EntityRef(id: sessionId)
                ))).enterWaitingRoom
                if let url = entered.url.flatMap(URL.init(string:)) {
                    let outcome = await waitOnWaitingRoomSocket(connectWaitingRoom(url), ticket: waitingRoomTicket) { status in
                        show(status)
                    }
                    if outcome == .admitted { return }
                    if outcome == .joined { attempt = 0 }
                } else if entered.errors.isEmpty {
                    waitingRoom = .notRequired
                    return
                }
            } catch where error.isCancellation {
                return
            } catch {
                // Offline for a moment: keep the place shown and try again.
            }
            // Back off a little longer each time, so a deploy that drops every
            // socket is not every buyer reconnecting in the same second.
            let delay = min(30.0, pow(2.0, Double(attempt))) * Double.random(in: 0.5...1.5)
            attempt += 1
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// Shows where the room says the buyer stands.
    private func show(_ status: WaitingRoomStatusData) {
        waitingRoomTicket = status.ticket ?? waitingRoomTicket
        switch status.state {
        case "admitted":
            waitingRoom = .admitted(token: status.admissionToken, expiresAt: status.admissionExpiresAt)
        case "waiting":
            waitingRoom = .waiting(position: status.position ?? 1, estimatedWaitSeconds: status.estimatedWaitSeconds ?? 0)
        default:
            // Refused (the room busy): keep the place shown and try again.
            break
        }
    }

    /// When the buyer's turn ends, once admitted on a high-demand show — said
    /// over the ticket picker, so the deadline is never a surprise at checkout.
    public var admissionDeadline: Date? {
        guard detail?.highDemand == true, phase == .choosing,
              case .admitted(_, let expiresAt) = waitingRoom else { return nil }
        return expiresAt
    }

    /// Whether the buyer was admitted and their turn has run out.
    private var admissionLapsed: Bool {
        guard case .admitted(_, let expiresAt) = waitingRoom, let expiresAt else { return false }
        return expiresAt.isAtOrBefore(Date())
    }

    /// The admission ran out (the server refused it): back to the line.
    private func rejoinIfAdmissionLapsed() {
        guard admissionLapsed else { return }
        waitingRoom = nil
        waitingRoomTicket = nil
    }

    /// Re-prices the order once the picks settle; a bad code comes back here.
    public func schedulePreview() {
        previewTask?.cancel()
        // A guest still being typed is quoted under a placeholder name, so
        // the total re-prices as the party grows (`quoted`).
        guard let detail, !joinsWaitlist, !detail.ticketTypes.isEmpty ? tickets.partySize > 0 : true,
              let input = checkoutInput(taxCalculationId: nil, preview: true) else {
            preview = nil
            return
        }
        let credit = spendingCreditId
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let result = try await host.client.run(PreviewSessionCheckoutQuery(variables: input)).previewCheckout
                guard !Task.isCancelled else { return }
                if let message = result.errors.combinedMessage {
                    preview = nil
                    error = message
                } else {
                    preview = result
                    previewCreditId = credit
                    error = nil
                }
            } catch {}
        }
    }

    /// What the applied discount takes off, from the current quote.
    public var appliedDiscountAmount: Int? {
        guard appliedDiscountCode != nil, let preview = currentPreview, preview.discountTotal > 0 else { return nil }
        return preview.discountTotal
    }

    /// What the applied gift card covers, from the current quote: never
    /// more than the total it pays.
    public var appliedGiftCardAmount: Int? {
        guard appliedGiftCardCode != nil, let preview = currentPreview,
              let credit = preview.credit("giftCard"), credit > 0 else { return nil }
        return min(credit, preview.total)
    }

    /// Tries the typed discount code; it sticks only when the server credits it.
    public func applyDiscountCode() async {
        guard let candidate = discountCode.nilIfBlank, !isApplyingCode else { return }
        isApplyingCode = true
        discountCodeError = nil
        defer { isApplyingCode = false }
        switch await quote(discountCode: candidate, giftCardCode: appliedGiftCardCode) {
        case .success(let priced) where (priced.credit("discountCode") ?? 0) > 0 || priced.discountTotal > 0:
            appliedDiscountCode = candidate
            discountCode = ""
            schedulePreview()
        case .success(let priced):
            discountCodeError = priced.message(for: "discountCode") ?? L10n.string("checkout.discountCode.invalid")
        case .failure(let message):
            discountCodeError = message.text
        }
    }

    /// Tries the typed gift-card code; it sticks only when it covers something.
    public func applyGiftCardCode() async {
        guard let candidate = giftCardCode.nilIfBlank, !isApplyingCode else { return }
        isApplyingCode = true
        giftCardCodeError = nil
        defer { isApplyingCode = false }
        switch await quote(discountCode: appliedDiscountCode, giftCardCode: candidate) {
        case .success(let priced) where (priced.credit("giftCard") ?? 0) > 0:
            // A code applied from the sheet replaces the held card for this
            // checkout; the card pays the rest.
            giftCardId = nil
            appliedGiftCardCode = candidate
            giftCardCode = ""
            schedulePreview()
        case .success(let priced):
            giftCardCodeError = priced.message(for: "giftCardCode") ?? L10n.string("checkout.giftCardCode.invalid")
        case .failure(let message):
            giftCardCodeError = message.text
        }
    }

    public func removeDiscountCode() {
        appliedDiscountCode = nil
        discountCodeError = nil
        schedulePreview()
    }

    public func removeGiftCardCode() {
        appliedGiftCardCode = nil
        giftCardCodeError = nil
        schedulePreview()
    }

    private struct QuoteFailure: Error { let text: String }

    /// One quote with the codes to try in place of the applied ones, run at
    /// once rather than on the picks' debounce.
    private func quote(discountCode: String?, giftCardCode: String?) async -> Result<PreviewSessionCheckoutQuery.Data.Preview, QuoteFailure> {
        guard var input = checkoutInput(taxCalculationId: nil, preview: true) else {
            return .failure(QuoteFailure(text: L10n.string("checkout.discountCode.invalid")))
        }
        input.discountCode = discountCode
        input.giftCardCode = giftCardCode
        do {
            return .success(try await host.client.run(PreviewSessionCheckoutQuery(variables: input)).previewCheckout)
        } catch {
            return .failure(QuoteFailure(text: error.sessionsFriendlyMessage))
        }
    }

    public func submit() async {
        if joinsWaitlist {
            await joinWaitlist()
            return
        }
        // Buying a pass: it is bought first, as its own order, and the place
        // is then booked with the credit it minted. The sheet stays exactly
        // as the buyer saw it from the tap until the booked page — only Pay
        // spins — so what the purchase changes (the pass now held, no pass
        // left to buy) is kept off it while the booking is made.
        var bought: BoughtPass?
        if let pass = buyingPass {
            guard canSubmit, let result = await buyPass(pass) else { return }
            bought = result
        } else {
            guard canSubmit else { return }
        }
        // Only a quote priced the way this order pays: one for the card is
        // no tax figure for a pass.
        guard let detail, let input = checkoutInput(
            taxCalculationId: bought == nil ? currentPreview?.taxCalculationId : nil,
            credit: bought?.credit.id
        ) else {
            if let bought { await settle(bought) }
            return
        }
        phase = .submitting
        error = nil
        let partySize = placesCount
        // A single-use pass bought for this booking is spent by it: its
        // "None remaining" would be noise, as on the web.
        let boughtSingleUse = bought?.singleUse ?? false
        let credit = bought?.credit ?? creditOptions.first { $0.id == spendingCreditId }
        // What the card pays for the place itself: nothing past a pass's
        // own per-ticket fees once one is bought for it.
        let placeDue = bought == nil ? amountDue : tickets.feeOnEntitlement
        let paymentLine = Self.paymentLine(
            credit: credit,
            places: partySize,
            singleUse: boughtSingleUse,
            amountDue: placeDue,
            money: host.money
        )
        var chipLines = Self.paymentChipLines(
            credit: credit,
            places: partySize,
            singleUse: boughtSingleUse,
            amountDue: placeDue,
            money: host.money
        )
        var refusedForPlaces = false
        var refusedForAgeRuleOnly = false
        // The order's confirmation code, from whichever answer carries it.
        var code: String?
        var receipt: String?
        // The cards that paid, for the payment card's "Visa •••• 4242".
        var cards: [SessionPurchaseData.Card] = []
        // The places the order booked, for a guest-only confirmation's rows.
        var bookings: [SessionPurchaseData.Booking] = []
        let outcome = await CheckoutRunner.run(
            host: host,
            publishableKey: detail.stripePublishableKey,
            paidPurchase: paidPurchase,
            testCard: testCard,
            mint: SessionCheckoutMutation(variables: input),
            mintPayload: { data in
                code = data.checkout.purchase?.bookedConfirmationCode ?? code
                receipt = data.checkout.purchase?.receiptLink ?? receipt
                bookings = data.checkout.purchase?.bookings ?? bookings
                return data.checkout
            },
            complete: { CompleteSessionPurchaseMutation(variables: .init(purchase: $0)) },
            completePayload: { data in
                code = data.completePurchase.purchase?.bookedConfirmationCode ?? code
                receipt = data.completePurchase.purchase?.receiptLink ?? receipt
                cards = data.completePurchase.purchase?.cards ?? cards
                if let booked = data.completePurchase.purchase?.bookings, !booked.isEmpty { bookings = booked }
                return data.completePurchase
            },
            // The order holds the places now, for a full payment window; a
            // checkout that fails before it exists keeps counting down.
            onMinted: { placeHold.settle() },
            // The places went before any charge: the hold ends the way a
            // refused renewal does, and says so where Pay was — not as an
            // error over the form.
            onPlacesRefused: { left in
                refusedForPlaces = true
                if left == 0 { soldOutAtPay = true }
                placeHold.refusedAtPay(placesLeft: left)
            },
            // Refused for the age rule: the same message, on the same row,
            // rather than the server's sentence over the form.
            onRefused: { errors in
                guard errors.contains(where: Self.isAgeRuleError) else { return }
                ageRuleAccepted = false
                ageRuleInvalid = true
                refusedForAgeRuleOnly = errors.allSatisfy(Self.isAgeRuleError)
            }
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            chipLines = Self.paidByCards(chipLines, cards: cards, money: host.money)
            // `SetMyEmailMarketingConsent` is a `Me` write — a guest has none.
            if !checksOutAsGuest, form.hasEmailMarketingBlock, form.emailMarketingConsent {
                _ = try? await host.client.run(SetMyEmailMarketingConsentMutation(variables: .init(
                    business: EntityRef(id: detail.businessId)
                )))
            }
            bookedSeatLabels = heldSeatLabels
            bookedSeatIds = heldSeatIds
            bookedPartySpots = partySpots
            bookedAttendee = attendee
            bookedAdmissions = partySize
            bookedPaymentLine = paymentLine
            bookedPaymentChipLines = chipLines
            bookedReceiptLink = receipt
            bookedConfirmationCode = code
            if attendee == .guest {
                bookedGuests = Self.bookedGuests(
                    bookings: bookings,
                    names: [guestName.nilIfBlank] + party.checkoutGuests.map(\.name),
                    orderCode: code,
                    payment: chipLines.isEmpty && receipt == nil
                        ? nil
                        : BookingPaymentLine(title: paymentLine ?? "", subtitle: nil, receiptLink: receipt, lines: chipLines)
                )
                bookedGuestCheckIn = Self.guestCheckIn(bookedGuests, host: host)
            } else {
                bookedGuests = []
                bookedGuestCheckIn = nil
            }
            // A ticket order's tickets are read back for their stubs; a
            // plain place has none to show.
            if attendee != .guest, detail.isTicketed, let booking = bookings.first {
                bookedTickets = BookingManagementModel(host: host, bookingId: booking.id)
            } else {
                bookedTickets = nil
            }
            guestAccountOffer = makeGuestAccountOffer(detail, waitlisted: false)
            phase = .booked
            landing = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: BookingLanding.disc)
                withAnimation(.easeInOut(duration: 0.22)) { self?.landing = false }
            }
            // The room this booking was made on, for the session page the
            // sheet closes onto: it draws at once, its read confirming it.
            if let room = justBookedRoom {
                BookedRoomCache.rooms[sessionId.rawValue] = room
            }
        case .canceled:
            phase = .choosing
        case .paidButIncomplete(let purchase, let message):
            paidPurchase = purchase
            error = message
            phase = .choosing
        case .failed(let message):
            error = refusedForPlaces || refusedForAgeRuleOnly ? nil : message
            phase = .choosing
            rejoinIfAdmissionLapsed()
            // A seat can lapse or be lost while paying; show what's true now.
            await loadSeats(seatedSections)
        }
        // The challenge token is single use: once a checkout minted with it
        // didn't complete, the next attempt needs a fresh one.
        if phase == .choosing, checksOutAsGuest { guest?.resetChallenge() }
        // The pass was bought but the booking wasn't made: the pass stays
        // the buyer's, now picked as the way to pay, so a retry books with it
        // rather than buying another.
        if phase == .choosing, let bought { await settle(bought) }
    }

    /// A pass bought for this booking: the credit it minted, and whether it
    /// was a single-use pass (which the booking then spends whole).
    struct BoughtPass {
        let credit: BookingCreditOption
        let singleUse: Bool
    }

    /// Puts the sheet on what a bought pass left it with once the booking
    /// it was bought for didn't go through: the pass held, picked to pay.
    private func settle(_ bought: BoughtPass) async {
        phase = .choosing
        await load()
        buyPassId = nil
        creditId = creditOptions.contains { $0.id == bought.credit.id } ? bought.credit.id : creditOptions.first?.id
    }

    /// A guest-only order's places as the "Added" step's rows, in the order
    /// the checkout sent them: the first guest, then the party's. Each holds
    /// its own booking's code (the order's, on the first, when the booking
    /// carries none); the one order's payment card sits on the first, so
    /// what paid is said once. An unnamed guest is "Guest 1", "Guest 2".
    nonisolated static func bookedGuests(
        bookings: [SessionPurchaseData.Booking],
        names: [String?],
        orderCode: String?,
        payment: BookingPaymentLine?
    ) -> [BookedGuest] {
        var unnamed = 0
        return bookings.enumerated().map { index, booking in
            let name = index < names.count ? names[index]?.nilIfBlank : nil
            if name == nil { unnamed += 1 }
            return BookedGuest(
                id: booking.id.rawValue,
                name: name ?? BookedGuest.unnamedName(unnamed),
                isNamed: name != nil,
                spotId: booking.spot?.id.rawValue,
                spotLabel: booking.spot?.label,
                payment: index == 0 ? payment : nil,
                confirmationCode: booking.confirmationCode?.nilIfBlank ?? (index == 0 ? orderCode?.nilIfBlank : nil)
            )
        }
    }

    /// The first guest's booking, carrying the others' codes: the check-in
    /// step's stub and code sheet, named for the guests rather than "You".
    static func guestCheckIn(_ guests: [BookedGuest], host: VerticalsHost) -> BookingManagementModel? {
        guard let first = guests.first else { return nil }
        let model = BookingManagementModel(host: host, bookingId: first.bookingId)
        model.guestName = first.name
        model.guestCodes = guests.dropFirst().map {
            GuestCheckInCode(bookingId: $0.bookingId, name: $0.name, isNamed: $0.isNamed, spotLabel: $0.spotLabel)
        }
        return model
    }

    /// The booked confirmation's payment line: the pass or membership and
    /// what is left on it after this booking ("Drop-In Class · 2 remaining",
    /// "None remaining" once spent, the name alone when it is unlimited or a
    /// single-use pass bought for this booking), else the amount the card
    /// paid; nil when nothing was owed.
    nonisolated static func paymentLine(
        credit: BookingCreditOption?,
        places: Int,
        singleUse: Bool,
        amountDue: Int,
        money: (Int) -> String
    ) -> String? {
        if let credit {
            let remaining = credit.creditsRemaining.map { max(0, $0 - credit.credits(for: places)) }
            let left: String? = singleUse ? nil : remaining.map {
                $0 == 0 ? L10n.string("booking.paid.noneRemaining") : L10n.string("booking.paid.remaining \($0)")
            }
            return [credit.name, left].compactMap { $0 }.joined(separator: " · ")
        }
        return amountDue > 0 ? money(amountDue) : nil
    }

    /// The booked step's payment card lines for the order just placed: the
    /// pass or membership with what it has left, else what the card paid —
    /// `paymentLine` as the card the session page's booked step draws.
    nonisolated static func paymentChipLines(
        credit: BookingCreditOption?,
        places: Int,
        singleUse: Bool,
        amountDue: Int,
        money: (Int) -> String
    ) -> [BookedPaymentChipLine] {
        var lines: [BookedPaymentChipLine] = []
        if let credit {
            let remaining = credit.creditsRemaining.map { max(0, $0 - credit.credits(for: places)) }
            let left: String? = singleUse ? nil : remaining.map {
                $0 == 0 ? L10n.string("booking.paid.noneRemaining") : L10n.string("booking.paid.remaining \($0)")
            }
            lines.append(.init(
                id: "credit",
                method: credit.kind == .membership ? .membership(art: credit.artURL) : .pass(art: credit.artURL),
                label: credit.name,
                detail: left,
                // Opens its purchase page, which lists every booking made with it.
                target: .entitlement(id: credit.id)
            ))
        }
        if amountDue > 0 {
            lines.append(.init(id: "paid", method: nil, label: L10n.string("booking.payment.paidLabel"), amount: money(amountDue)))
        }
        return lines
    }

    /// The card that paid in place of the chip's "Paid" line: each card as
    /// its brand's tile and "Visa •••• 4242" — or "Apple Pay •••• 4242" — with
    /// what it paid. One card keeps the line's own amount (what the place
    /// cost); with none read back, the lines are left as they were.
    nonisolated static func paidByCards(
        _ lines: [BookedPaymentChipLine],
        cards: [SessionPurchaseData.Card],
        money: (Int) -> String
    ) -> [BookedPaymentChipLine] {
        guard !cards.isEmpty, let paid = lines.firstIndex(where: { $0.id == "paid" }) else { return lines }
        let line = lines[paid]
        let cardLines: [BookedPaymentChipLine] = cards.map { card in
            .card(brand: card.brand, last4: card.last4, wallet: card.wallet, amount: cards.count == 1 ? line.amount : money(card.amount))
        }
        var out = lines
        out.replaceSubrange(paid...paid, with: cardLines)
        return out
    }

    /// Buys `pass` as its own order — the web's buy-a-pass chain — and reads
    /// back the credit it minted from the session's payment options, for the
    /// booking to spend. Nil when the pass didn't land; the booking is then
    /// left alone. The read-back is kept off the sheet: it still shows the
    /// pass being bought, Pay spinning, until the booking is made (or, should
    /// it fail, ``settle(_:)`` puts the pass on it as the way to pay, as on
    /// the web).
    private func buyPass(_ pass: BuyablePass) async -> BoughtPass? {
        phase = .submitting
        error = nil
        let before = Set(detail?.creditOptions.map(\.id) ?? [])
        let quoted = passQuoteId == pass.id ? passQuote?.taxCalculationId : nil
        let outcome = await CheckoutRunner.run(
            host: host,
            publishableKey: pass.stripePublishableKey,
            paidPurchase: paidPassPurchase,
            testCard: testCard,
            mint: ProductCheckoutMutation(variables: CheckoutInput(
                items: [CheckoutItemInput(product: ProductItemInput(id: pass.id))],
                taxCalculationId: quoted
            )),
            mintPayload: \.checkout,
            complete: { CompleteSessionPurchaseMutation(variables: .init(purchase: $0)) },
            completePayload: \.completePurchase
        )
        switch outcome {
        case .completed:
            paidPassPurchase = nil
        case .canceled:
            phase = .choosing
            return nil
        case .paidButIncomplete(let purchase, let message):
            paidPassPurchase = purchase
            error = message
            phase = .choosing
            return nil
        case .failed(let message):
            error = message
            phase = .choosing
            return nil
        }
        // The pass is the buyer's now: read it back as a credit to spend —
        // without putting the answer on the sheet, which would redraw it
        // around the pass now held while the booking is still being made.
        let fresh = try? await fetch(SessionBookingQuery(variables: .init(
            id: sessionId,
            spotHolderKey: holderKey,
            forGuest: attendee == .guest
        )))
        let options = fresh?.session
            .flatMap { BookableSession(data: $0, me: fresh?.me, botChallengeSiteKey: fresh?.services?.botChallenge.siteKey) }
            .map { BookingCreditOption.offered($0.creditOptions, units: max(1, placesCount), startsAt: $0.startAt) } ?? []
        guard let credit = options.first(where: { $0.productId == pass.id && !before.contains($0.id) })
            ?? options.first(where: { $0.productId == pass.id }) else {
            // Bought, but not to be found to book with: say so over the
            // sheet as it now is, the pass held.
            await load()
            buyPassId = nil
            phase = .choosing
            error = L10n.string("booking.buyPass.bookWithIt")
            return nil
        }
        return BoughtPass(credit: credit, singleUse: pass.sessionCount == 1)
    }

    /// How long to wait before asking again for a pass quote that failed, one
    /// entry per retry: the web's `QUOTE_RETRY_DELAYS_MS` (SessionSheetModel.ts).
    static let passQuoteRetryDelays: [Duration] = [.seconds(1), .seconds(3), .seconds(8)]

    /// Prices the pass to buy, tax in, as the product checkout will. A request
    /// that fails is asked for again on ``passQuoteRetryDelays`` while the same
    /// pass stays picked: a newer pick cancels this task, and picking the same
    /// pass again does nothing (`buyPassId`'s `didSet`), so without it one
    /// dropped request left the untaxed list price on Pay.
    private func schedulePassQuote() {
        passQuoteTask?.cancel()
        guard let pass = buyingPass else {
            passQuote = nil
            passQuoteId = nil
            return
        }
        passQuoteTask = Task {
            for attempt in 0...Self.passQuoteRetryDelays.count {
                do {
                    let result = try await host.client.run(PreviewProductCheckoutQuery(variables: CheckoutInput(
                        items: [CheckoutItemInput(product: ProductItemInput(id: pass.id))]
                    ))).previewCheckout
                    guard !Task.isCancelled else { return }
                    if let message = result.errors.combinedMessage {
                        passQuote = nil
                        error = message
                    } else {
                        passQuote = result
                        passQuoteId = pass.id
                        error = nil
                    }
                    return
                } catch {
                    // The pass's own price stands until a quote lands; the
                    // checkout still charges the taxed total.
                }
                guard attempt < Self.passQuoteRetryDelays.count else { return }
                do {
                    try await Task.sleep(for: Self.passQuoteRetryDelays[attempt])
                } catch {
                    return
                }
                guard !Task.isCancelled, buyPassId == pass.id else { return }
            }
        }
    }

    /// Joins the waitlist. Nothing is charged now: a pass or membership the
    /// buyer picks is recorded as how they mean to pay, and a card place is
    /// offered and paid for when it opens (the apps don't capture a card for
    /// automatic promotion).
    private func joinWaitlist() async {
        guard canSubmit, let detail else { return }
        phase = .submitting
        error = nil
        let credit = creditOptions.first { $0.id == creditId }
        do {
            let result = try await host.client.run(JoinBookingWaitlistMutation(variables: .init(
                session: EntityRef(id: sessionId),
                participant: participantInput,
                admissions: max(1, tickets.partySize),
                intendedPaymentMethod: credit.map { $0.kind == .pass ? "pass" : "membership" },
                buyer: checksOutAsGuest ? guest?.input : nil,
                formData: form.formData
            ))).joinBookingWaitlist
            if let message = result.errors.combinedMessage {
                error = message
                phase = .choosing
                if checksOutAsGuest { guest?.resetChallenge() }
                return
            }
            bookedAdmissions = max(1, tickets.partySize)
            guestAccountOffer = makeGuestAccountOffer(detail, waitlisted: true)
            phase = .waitlisted(position: detail.showsWaitlistPosition ? result.booking?.waitlistPosition : nil)
        } catch {
            self.error = error.userFacingMessage
            phase = .choosing
        }
    }
}

/// Reads the waiting room's admission for a hold sent from outside the model.
@MainActor
private final class AdmissionTokenBox {
    var read: () -> String? = { nil }
}

/// Where the buyer stands in a session's waiting room.
public enum WaitingRoomPlace: Equatable, Sendable {
    case joining
    /// 1 is next.
    case waiting(position: Int, estimatedWaitSeconds: Int)
    case admitted(token: String?, expiresAt: Date?)
    /// The session sells without a room.
    case notRequired
}

extension SeatLayout {
    static func bounds(of seats: [Seat]) -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        SeatLayout(seats: seats).bounds
    }

    init(seats: [Seat]) {
        self.seats = seats
    }
}

extension BookableSession {
    /// The ticket picker's order-wide stop: the activity's per-order limit,
    /// or what the viewer may still add under a high-demand on-sale's
    /// per-buyer limit, whichever is smaller. Checkout refuses past either,
    /// so the steppers stop where the refusal would start. Nil when neither
    /// applies.
    public static func ticketLimit(perOrder: Int?, viewerRemaining: Int?) -> Int? {
        switch (perOrder, viewerRemaining) {
        case let (order?, remaining?): min(order, max(0, remaining))
        case let (order?, nil): order
        case let (nil, remaining?): max(0, remaining)
        case (nil, nil): nil
        }
    }
}

/// A pass the session's checkout offers to buy and book with at once — the
/// web's "Buy a pass" (`BuyPassPaymentOption`): bought first, as its own
/// order, then spent on this booking.
public struct BuyablePass: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let price: Int
    public let effectivePrice: Int
    /// Credits it holds; nil for an unlimited pass.
    public let sessionCount: Int?
    /// What one place costs on it.
    public let creditCost: Int
    /// A first-purchase-only offer.
    public let introOffer: Bool
    /// The business-mode key its checkout confirms with.
    public let stripePublishableKey: String?
    /// Its artwork — the face of its wallet card — or nil for the brand's card.
    public let imageURL: URL?
    public let imageThumbHash: String?
    /// How long it stays usable once bought; nil when it never expires. An
    /// unlimited pass always has one.
    public let expiration: ProductExpiration?

    public init(
        id: ID, name: String, price: Int, effectivePrice: Int, sessionCount: Int?, creditCost: Int,
        introOffer: Bool, stripePublishableKey: String?, imageURL: URL? = nil, imageThumbHash: String? = nil,
        expiration: ProductExpiration? = nil
    ) {
        self.expiration = expiration
        self.imageURL = imageURL
        self.imageThumbHash = imageThumbHash
        self.id = id
        self.name = name
        self.price = price
        self.effectivePrice = effectivePrice
        self.sessionCount = sessionCount
        self.creditCost = creditCost
        self.introOffer = introOffer
        self.stripePublishableKey = stripePublishableKey
    }

    /// What it holds, in the business's words: "10 classes", or "Unlimited
    /// classes" for an unlimited pass (no count).
    func allowance(_ vocabulary: BusinessVocabulary) -> String {
        sessionCount.map(vocabulary.productSessionCount) ?? vocabulary.productUnlimitedSessions
    }

    /// What it holds and for how long, as the price board's line says it:
    /// "Unlimited classes · Use within 30 days", "10 classes · Use by Mar 1",
    /// or just "10 classes" for a pass that never expires. A "Use by" date
    /// reads on the business's calendar (`timeZone`).
    func summary(_ vocabulary: BusinessVocabulary, timeZone: TimeZone, now: Date = .now) -> String {
        [allowance(vocabulary), expiration?.validity(timeZone: timeZone, now: now)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// What one session costs on it, for a pack of two or more; nil otherwise
    /// — an unlimited pass has no per-session price.
    public var perSessionPrice: Int? {
        guard let count = sessionCount, count > 1 else { return nil }
        return Int((Double(effectivePrice) / Double(count)).rounded())
    }

    /// The pass to tag "Best value": the lowest price per session among the
    /// packs that aren't intro offers — a one-off or an intro offer would win
    /// by design — and only when there is a real difference to point at. The
    /// web's `buyPassCardItems` rule.
    static func bestValueId(in passes: [BuyablePass]) -> ID? {
        let packs = passes.filter { !$0.introOffer }.compactMap { pass in pass.perSessionPrice.map { (pass.id, $0) } }
        guard packs.count > 1, Set(packs.map(\.1)).count > 1 else { return nil }
        return packs.min { $0.1 < $1.1 }?.0
    }

    /// Whether it holds enough for `units` places. An unlimited pass covers
    /// its holder's own place only, never a guest's: a party of one.
    public func covers(units: Int) -> Bool {
        sessionCount.map { $0 >= creditCost * max(1, units) } ?? (max(1, units) <= 1)
    }

    /// The pass a checkout starts on when the buyer holds nothing to spend:
    /// the first offered, but only when it costs less than one place paid
    /// for by card (`cardSubtotal`, before tax). A buyer is never started
    /// on a $395 pack, or a drop-in at the class's own price, they didn't
    /// choose. The web's `passToPreselect`.
    static func preselected(in passes: [BuyablePass], cardSubtotal: Int) -> BuyablePass? {
        guard let first = passes.first, first.effectivePrice < cardSubtotal else { return nil }
        return first
    }

    /// The passes the answer offers: intro offers first, cheapest first
    /// among them, and the rest in the server's (the business's) order —
    /// the web's `introOffersFirst`.
    static func offered(in options: [SessionBookingQuery.SessionData.PaymentResolution.Option]) -> [BuyablePass] {
        guard let option = options.first(where: { $0.typename == "BuyPassPaymentOption" }) else { return [] }
        let costs = Dictionary((option.passCreditCosts ?? []).map { ($0.passId, $0.creditCost) }, uniquingKeysWith: { first, _ in first })
        let passes = (option.passes ?? []).map { pass in
            BuyablePass(
                id: pass.id,
                name: pass.name?.nilIfBlank ?? L10n.string("booking.payment.credit"),
                price: pass.price,
                effectivePrice: pass.effectivePrice ?? pass.price,
                sessionCount: pass.sessionCount,
                creditCost: max(1, costs[pass.id] ?? 1),
                introOffer: pass.purchaseRules?.introOffer ?? false,
                stripePublishableKey: pass.stripePublishableKey,
                imageURL: pass.featuredImage?.url.flatMap(URL.init(string:)),
                imageThumbHash: pass.featuredImage?.thumbhash,
                expiration: pass.expiration
            )
        }
        // Enumerated so intro offers at one price keep the server's order.
        let intros = passes.enumerated().filter { $0.element.introOffer }
            .sorted { ($0.element.effectivePrice, $0.offset) < ($1.element.effectivePrice, $1.offset) }
            .map(\.element)
        return intros + passes.filter { !$0.introOffer }
    }
}
