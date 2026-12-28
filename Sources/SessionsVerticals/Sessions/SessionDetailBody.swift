import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// What a session's detail page shows, whichever app loaded it.
public struct SessionDetailContent: Sendable, Hashable {
    /// The way from this one date to the rest of them: "All performances" of
    /// a show, "All dates" of a class that repeats.
    public struct DatesLink: Sendable, Hashable {
        public enum Kind: Sendable, Hashable {
            case performances
            case dates
        }

        public let kind: Kind
        public let activityId: ID
        /// The show or class, named for VoiceOver's out-of-context reading.
        public let activityName: String
        /// The business, whose showtimes hold the show's run.
        public let handle: String
        /// The activity's own page: where a date list ends up with nothing nearer.
        public let url: URL?

        /// Which link a session offers, if any — the web's `MoreLinks`: a
        /// performance always has a run to show; a class only when it
        /// repeats and has a page to go to.
        public init?(
            activityId: ID?,
            activityName: String?,
            type: String?,
            isRecurring: Bool?,
            url: URL?,
            handle: String,
            showtimeCount: Int? = nil
        ) {
            guard let activityId, let activityName else { return nil }
            if type != nil, BusinessVocabulary.activitySaysTickets(type: type) {
                // A one-off has no other nights to go to.
                if let showtimeCount, showtimeCount <= 1 { return nil }
                kind = .performances
            } else if isRecurring == true, url != nil {
                kind = .dates
            } else {
                return nil
            }
            self.activityId = activityId
            self.activityName = activityName
            self.url = url
            self.handle = handle
        }
    }

    public struct Instructor: Identifiable, Sendable, Hashable {
        public let id: ID
        public let name: String
        public let photoURL: URL?
        public let photoThumbHash: String?
        public let pronouns: String?
        /// The assignment's `role` as the wire says it ("instructor",
        /// "instructor.lead", "host"…), for the chip's role line.
        public let role: String?

        public init(id: ID, name: String, photoURL: URL?, photoThumbHash: String?, pronouns: String? = nil, role: String? = nil) {
            self.id = id
            self.name = name
            self.photoURL = photoURL
            self.photoThumbHash = photoThumbHash
            self.pronouns = pronouns
            self.role = role
        }

        public var preview: StaffPreview {
            StaffPreview(id: id, name: name, photoURL: photoURL, photoThumbHash: photoThumbHash)
        }
    }

    public let id: ID
    public let title: String
    public let startAt: Date?
    public let endAt: Date?
    /// A one-off's own date line (`EventDateLine`), in place of the long form.
    public let eventDateLine: String?
    /// The price row ("$28", "From $25", "Included"), or nil for a free or
    /// unpriced session — `SessionPrice`, the web's `sessionPriceRow`.
    public let price: SessionPrice?
    /// `Session.availability`: open, fewLeft, lastSpot or soldOut.
    public let availability: String?
    public let waitlistEnabled: Bool
    public let description: String?
    public let locationName: String?
    public let locationAddress: String?
    public let latitude: Double?
    public let longitude: Double?
    public let instructors: [Instructor]
    /// Who performs on this date: the session's own lineup, else its
    /// activity's. Nil when nothing is billed.
    public let lineup: Lineup?
    /// The `sessions.trailer` link, as a tile.
    public let trailer: VideoLink?
    /// The door age rule (the activity's age checked at the door), among the first facts.
    public let admissionAge: AdmissionAge
    /// The row group under the session's own rows, out to its other dates.
    public let datesLink: DatesLink?
    /// Drawn from the row that opened the page (`init(preview:)`), before the
    /// session itself has loaded: the price, availability and map are not
    /// known yet, and nothing on the page acts.
    public fileprivate(set) var isPreview = false
    /// A preview whose row knew the instructors and About (see
    /// `SessionDetailPreview.knowsDetails`).
    public fileprivate(set) var previewKnowsDetails = true
    /// A preview holding the "All dates" row's place.
    public fileprivate(set) var previewReservesDatesLink = false
    /// A preview whose row didn't say whether the activity has a photo (a
    /// link, Siri, a staff member's list): the cover's band is held, since
    /// most sessions open on one, so the title lands where it will stay.
    public fileprivate(set) var previewHoldsCover = false
    /// A league fixture's session: the page leads with the match
    /// (``SessionFixtureCover``) — the session's `match`, two-sided.
    public let isLeagueFixture: Bool
    /// A performance (a show, a screening): its booked page says "About
    /// this show", as the web does, where a class says "About this class".
    public let saysTickets: Bool
    /// The activity's cover photo, leading the page as on the web; nil for
    /// none. Host-relative as the API sends it.
    public let coverImageURL: URL?
    public let coverThumbHash: String?
    /// A show's key art (`Activity.posterImage`, a performance's only): the
    /// band stands it whole in front of the cover photo blurred, else of
    /// itself blurred (``CoverBandArt``). Host-relative as the API sends it.
    public let posterImageURL: URL?
    public let posterThumbHash: String?
    /// The key art's own width / height, so the band draws it whole.
    public let posterAspect: CGFloat?
    /// The row's own smaller copy of the cover, drawn under the page's until
    /// that loads, so the photo the buyer tapped never steps back to its
    /// ThumbHash on the way in.
    public var coverPlaceholderURL: URL? = nil
    /// The business's clock: the time row says start–end on it, as the web does.
    public var timeZone: TimeZone? = nil
    /// The activity's catalog fields ("Level" → "Intermediate"), drawn as
    /// labelled tiles in the details sheet.
    public var metadata: [MetadataTile] = []
    /// The music playlist the business attached with the Music app: a row of
    /// its own in the details sheet, as the web's See more draws it.
    public var playlist: Playlist? = nil

    /// A session's playlist: the service it is on and its page there. Its
    /// name is looked up on the service, so the details sheet reads it on
    /// its own (``SessionPlaylistNameQuery``) rather than holding the page.
    public struct Playlist: Sendable, Hashable {
        public let service: MusicService
        public let url: URL

        public init(service: MusicService, url: URL) {
            self.service = service
            self.url = url
        }

        /// From the API's `Session.playlist`: nil for a service this build
        /// doesn't know or a link that isn't one.
        public init?(service: String, url: String) {
            guard let service = MusicService(rawValue: service), let url = URL(string: url) else { return nil }
            self.init(service: service, url: url)
        }
    }

    public struct MetadataTile: Sendable, Hashable, Identifiable {
        public let name: String
        public let value: String
        public var id: String { name }

        public init(name: String, value: String) {
            self.name = name
            self.value = value
        }

        /// The tiles worth drawing: a person-named field with a value, never
        /// a namespaced machine key (`sessions.trailer`, `spotify.playlist`).
        public static func tiles(_ entries: [(name: String, values: [String])]) -> [MetadataTile] {
            entries.compactMap { entry in
                let name = entry.name.trimmingCharacters(in: .whitespaces)
                let value = entry.values.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
                guard !name.isEmpty, !value.isEmpty, !name.contains("."), !value.hasPrefix("http") else { return nil }
                return MetadataTile(name: name, value: value)
            }
        }
    }

    public init(
        id: ID,
        title: String,
        startAt: Date?,
        endAt: Date?,
        eventDateLine: String? = nil,
        price: SessionPrice?,
        availability: String?,
        waitlistEnabled: Bool,
        description: String?,
        locationName: String?,
        locationAddress: String?,
        latitude: Double?,
        longitude: Double?,
        instructors: [Instructor],
        lineup: Lineup? = nil,
        trailer: VideoLink? = nil,
        admissionAge: AdmissionAge = .none,
        datesLink: DatesLink? = nil,
        isLeagueFixture: Bool = false,
        saysTickets: Bool = false,
        coverImageURL: URL? = nil,
        coverThumbHash: String? = nil,
        posterImageURL: URL? = nil,
        posterThumbHash: String? = nil,
        posterAspect: CGFloat? = nil
    ) {
        self.id = id
        self.title = title
        self.startAt = startAt
        self.endAt = endAt
        self.eventDateLine = eventDateLine
        self.price = price
        self.availability = availability
        self.waitlistEnabled = waitlistEnabled
        self.description = description
        self.locationName = locationName
        self.locationAddress = locationAddress
        self.latitude = latitude
        self.longitude = longitude
        self.instructors = instructors
        self.lineup = lineup
        self.trailer = trailer
        self.admissionAge = admissionAge
        self.datesLink = datesLink
        self.isLeagueFixture = isLeagueFixture
        self.saysTickets = saysTickets
        self.coverImageURL = coverImageURL
        self.coverThumbHash = coverThumbHash
        self.posterImageURL = posterImageURL
        self.posterThumbHash = posterThumbHash
        self.posterAspect = posterAspect
    }
}

extension SessionDetailContent {
    /// What the page's band (and its See more sheet's) shows, made absolute
    /// against `origin`: a show's key art whole in front of its photo, else
    /// the photo — the web's `resolveSessionCoverArt`. Nil for none (a
    /// league fixture leads with its match).
    public func bandArt(against origin: URL) -> CoverBandArt? {
        guard !isLeagueFixture else { return nil }
        return CoverBandArt.resolve(
            keyArt: posterImageURL.map { BookingRowCard.Cover(url: $0.resolvingAsset(against: origin), thumbHash: posterThumbHash) },
            keyArtAspect: posterAspect,
            photo: coverImageURL.map { BookingRowCard.Cover(url: $0.resolvingAsset(against: origin), thumbHash: coverThumbHash) }
        )
    }
}

/// What the row a session was opened from already knew about it: enough for
/// the detail's first frame to draw the date, the instructors, the place and
/// About while the rest loads. Each app builds one from its own row (the
/// white-label schedule, Go's business page and My Sessions).
///
/// The price is left out on purpose: the row's `cost` is the list price, but
/// the page's price row says "From $25", "Included" or "$28 plus tax" from the
/// session's tickets, the viewer's passes and the business's tax, which only
/// the session query knows. A skeleton there beats a price that changes.
public struct SessionDetailPreview: Sendable, Hashable, Identifiable {
    public let id: ID
    public let title: String
    public let startAt: Date?
    public let endAt: Date?
    public var description: String?
    public var locationName: String?
    public var locationAddress: String?
    public var instructors: [SessionDetailContent.Instructor]
    /// The viewer's place, when the row was one of their bookings. Its card
    /// draws at once, its actions held back until the booking has loaded.
    public var booking: BookingStatusCard.Status?
    /// The business's brand, when the screen the row sat on wore it, so the
    /// page opens in its colours rather than turning branded once loaded.
    public var brand: BrandTheme?
    /// Whether the row's query selected the session's instructors and About
    /// (the white-label schedule's does). When it didn't, empty means "not
    /// known yet", and the page holds their places with placeholders rather
    /// than drawing nothing for the session to push down.
    public var knowsDetails: Bool
    /// The row's list holds other dates of the same activity, so the page
    /// will most likely offer "All dates": its row's place is held.
    public var reservesDatesLink: Bool
    /// The activity's cover as the row drew it (host-relative, often a
    /// small rendition), so the page opens on the photo the buyer tapped.
    public var cover: BookingRowCard.Cover?
    /// Whether the row's query selected the cover: then a nil `cover` means
    /// the session has no photo and the page opens on its title. When it
    /// didn't, the page holds the cover's band.
    public var knowsCover: Bool
    /// The row the page zooms out of, when its list zooms (``SessionZoomScope``).
    public var zoom: SessionZoomSource?

    public init(
        id: ID,
        title: String,
        startAt: Date?,
        endAt: Date?,
        description: String? = nil,
        locationName: String? = nil,
        locationAddress: String? = nil,
        instructors: [SessionDetailContent.Instructor] = [],
        booking: BookingStatusCard.Status? = nil,
        brand: BrandTheme? = nil,
        knowsDetails: Bool = true,
        reservesDatesLink: Bool = false,
        cover: BookingRowCard.Cover? = nil,
        knowsCover: Bool = false,
        zoom: SessionZoomSource? = nil
    ) {
        self.id = id
        self.title = title
        self.startAt = startAt
        self.endAt = endAt
        self.description = description
        self.locationName = locationName
        self.locationAddress = locationAddress
        self.instructors = instructors
        self.booking = booking
        self.brand = brand
        self.knowsDetails = knowsDetails
        self.reservesDatesLink = reservesDatesLink
        self.cover = cover
        self.knowsCover = knowsCover || cover != nil
        self.zoom = zoom
    }
}

extension SessionDetailContent {
    /// The page as far as a row knows it. The body draws what's here and a
    /// placeholder for the price, the availability tag and the map, so the
    /// loaded page lands on the same layout.
    public init(preview: SessionDetailPreview) {
        self.init(
            id: preview.id,
            title: preview.title,
            startAt: preview.startAt,
            endAt: preview.endAt,
            price: nil,
            availability: nil,
            waitlistEnabled: false,
            description: preview.description,
            locationName: preview.locationName,
            locationAddress: preview.locationAddress,
            latitude: nil,
            longitude: nil,
            instructors: preview.instructors,
            coverImageURL: preview.cover?.url,
            coverThumbHash: preview.cover?.thumbHash
        )
        isPreview = true
        previewKnowsDetails = preview.knowsDetails
        previewReservesDatesLink = preview.reservesDatesLink
        previewHoldsCover = !preview.knowsCover
    }
}

extension BookingStatusCard.Status {
    /// The card a bookings list row's status opens on: `Booking.status` as
    /// the wire says it. Nil for a cancelled or unrecognised one, which the
    /// page shows no card for.
    public init?(bookingStatus: String, waitlistPosition: Int? = nil) {
        switch bookingStatus {
        case "confirmed": self = .confirmed
        case "waitlisted": self = .waitlisted(position: waitlistPosition)
        case "offered": self = .offered
        default: return nil
        }
    }
}

extension SessionDetailBooking {
    /// The viewer's place as their bookings list showed it: the status only,
    /// with the booked-on date and calendar links to follow.
    public init(previewing status: BookingStatusCard.Status) {
        self.init(status: status, bookedOn: nil, calendarURL: nil, googleCalendarURL: nil, detailURL: nil)
    }
}

/// A place the viewer booked for somebody else on the session — its own
/// booking and order — for the booked card's guest step: who, which spot,
/// what paid and its receipt. The web account booking page's guest rows.
public struct BookedGuest: Sendable, Hashable, Identifiable {
    /// The guest's own booking's id.
    public let id: String
    /// Their name, or "Guest 1" for a ticket guest never named
    /// (``unnamedName(_:)``).
    public let name: String
    /// False for a ticket guest never named: the "Added" heading counts
    /// them ("2 guests") rather than naming them.
    public let isNamed: Bool
    public let avatarURL: URL?
    public let avatarThumbHash: String?
    /// The spot they hold (its id, kept bare, and label), when the session has a map.
    public let spotId: String?
    public let spotLabel: String?
    /// What paid for their place, as the payment card draws it.
    public let payment: BookingPaymentLine?
    public let confirmationCode: String?

    public init(
        id: String,
        name: String,
        isNamed: Bool = true,
        avatarURL: URL? = nil,
        avatarThumbHash: String? = nil,
        spotId: String? = nil,
        spotLabel: String? = nil,
        payment: BookingPaymentLine? = nil,
        confirmationCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.isNamed = isNamed
        self.avatarURL = avatarURL
        self.avatarThumbHash = avatarThumbHash
        // Either spelling of a spot's id, compared bare.
        self.spotId = spotId.map(SpotIds.bare)
        self.spotLabel = spotLabel
        self.payment = payment
        self.confirmationCode = confirmationCode
    }

    /// "Guest 1", "Guest 2": a ticket guest never named, numbered among
    /// the unnamed.
    public static func unnamedName(_ number: Int) -> String {
        L10n.string("session.party.guest \(number)")
    }

    /// The guest's booking id, for its own check-in code and sheets.
    var bookingId: SessionsModels.ID { SessionsModels.ID(id) }

    /// Their face on the map and in the step; a host-relative photo is
    /// resolved on the app's origin.
    func face(origin: URL?) -> BookingFace {
        let url = avatarURL.flatMap { URL(string: $0.relativeString, relativeTo: origin)?.absoluteURL }
        return BookingFace(id: "guest-\(id)", name: name, url: url, thumbHash: avatarThumbHash)
    }
}

/// The viewer's place on the session, for the booking-status card.
public struct SessionDetailBooking: Sendable, Hashable {
    public let status: BookingStatusCard.Status
    public let bookedOn: Date?
    public let calendarURL: URL?
    public let googleCalendarURL: URL?
    public let detailURL: URL?
    /// The booking's confirmation code, for the card's chip.
    public let confirmationCode: String?
    /// What is still to come (`BookingTimeline.rows(justBooked: false, …)`).
    public let timeline: [BookingTimelineRow]
    /// What the buyer paid ("Paid $54.62"), drawn in the list price's row:
    /// a held place no longer costs the price, it cost this.
    public let payment: BookingPaymentLine?
    /// What cancelling does to the payment, under the menu's Cancel
    /// (``CancellationNotice/entryDetail(onWaitlist:preview:paidSomething:fundedByMembership:fundedByPass:money:)``).
    public let cancelDetail: String?
    /// The session sells buyer-picked ticket types and is worded as tickets
    /// (a performance, not a class's price bands): the More group offers
    /// "Get more tickets" (Update booking, adding seats) — the web's card and
    /// Android's `getsTickets`.
    public let sellsTickets: Bool

    public init(
        status: BookingStatusCard.Status,
        bookedOn: Date?,
        calendarURL: URL?,
        googleCalendarURL: URL?,
        detailURL: URL?,
        confirmationCode: String? = nil,
        timeline: [BookingTimelineRow] = [],
        payment: BookingPaymentLine? = nil,
        cancelDetail: String? = nil,
        sellsTickets: Bool = false
    ) {
        self.status = status
        self.bookedOn = bookedOn
        self.calendarURL = calendarURL
        self.googleCalendarURL = googleCalendarURL
        self.detailURL = detailURL
        self.confirmationCode = confirmationCode
        self.timeline = timeline
        self.payment = payment
        self.cancelDetail = cancelDetail
        self.sellsTickets = sellsTickets
    }
}

/// One session detail body, drawn by white label inside its carousel card and
/// by Sessions Go on a pushed page — each app keeps its own container, its
/// own navigation and its own sticky Book bar.
///
/// In order, as the web's session sheet: the photo; the title and when,
/// unless the container's header already says them; availability and the
/// booking-status card; the instructors (each opening `StaffSheet`); the
/// description, clamped; then the facts as one list — the price, how long,
/// where — the door age rule, and the session's other dates as a list of
/// their own.
public struct SessionDetailBody: View {
    let content: SessionDetailContent
    /// The viewer's live place; nil when they hold none (or cancelled).
    let booking: SessionDetailBooking?
    /// The title and the date, for a container whose own header doesn't
    /// already say them (the carousel card's does; a navigation bar's inline
    /// title is too small to lead the page, so it follows the heading in).
    let showsHeading: Bool
    /// Told whether the heading is on screen, so a navigation bar can show the
    /// title only once it has scrolled away.
    let onHeadingVisibilityChange: ((Bool) -> Void)?
    /// How far the cover photo runs up under the container's top chrome (a
    /// navigation bar and the status bar), when the container lets it; the
    /// photo grows by it so its own part stays the same.
    let coverTopInset: CGFloat
    /// The photo stretches on a pull past the top: a pushed page's. The
    /// carousel's card leaves it still, since its pull dismisses the card.
    let coverStretches: Bool
    /// The photo drifts, softens and dims as the page scrolls away: a
    /// pushed page's. A carousel card keeps it crisp, since the card grows
    /// into a page over that same scroll and its photo is what runs up
    /// under the status bar.
    let coverDrifts: Bool
    /// The foot of whatever floats over the page's top (a bar, a card's
    /// floating header), where the heading lifts off and hands the title
    /// over. Zero for none: the heading simply scrolls away.
    let headingBarBottom: CGFloat
    /// The side padding the container gives the body, which the photo
    /// bleeds back out through to run edge to edge.
    let gutter: CGFloat
    let isWorking: Bool
    let actionError: String?
    let management: BookingManagementModel?
    let onOpenInstructor: (SessionDetailContent.Instructor) -> Void
    /// "More with <instructor>" in the page's More group: the schedule,
    /// filtered to them, where the app has one to switch to. Nil opens
    /// their sheet, as the heading's chip does.
    let onOpenInstructorSchedule: ((SessionDetailContent.Instructor) -> Void)?
    let onInviteGuest: () -> Void
    let onAcceptOffer: () -> Void
    let onCancel: () -> Void
    /// Opens "All dates" where the app has somewhere nearer than the activity's
    /// web page; nil opens the page.
    let onOpenAllDates: (() -> Void)?
    /// "More from <business>" in the page's More group: the business's
    /// schedule, as the app reaches it. Nil leaves the row off.
    let bookMore: BookMore?
    /// The places the viewer booked for others on the session: the booked
    /// card's one "Added" step, a row each (or a card of its own when the
    /// viewer holds no place), their faces on the booked map.
    let guests: [BookedGuest]
    /// A guest's booking changed from its own sheet: the page rereads.
    let onGuestChanged: @MainActor () -> Void
    /// The business the session is at: its mark leads the heading (over the
    /// photo's foot) and the More rows that are the business's.
    let business: BookingRowCard.Business?
    /// Books the session, as the page's Book button does: the payment-way
    /// row ("Use Unlimited") leads into it. Nil while Book wouldn't book.
    let onBook: (() -> Void)?

    public struct BookMore {
        let businessName: String
        /// A performance's: its schedule is shows, so the row doesn't say sessions.
        let saysTickets: Bool
        let action: () -> Void

        public init(businessName: String, saysTickets: Bool = false, action: @escaping () -> Void) {
            self.businessName = businessName
            self.saysTickets = saysTickets
            self.action = action
        }
    }

    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    @Environment(\.openURL) private var openURL
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A league fixture's own fixture, for the cover that leads the page.
    @State private var fixtureModel: FixtureModel?
    /// The class's full details, over the page (See more, About this class).
    @State private var showsDetails = false
    /// Who leads it, when more than one does: the staff chip opens them all.
    @State private var showsStaff = false

    /// The booked page's About row says "show" for a performance. The
    /// preview doesn't know the activity yet, so it goes by the business's
    /// own vocabulary, which an all-performance business resolves to shows.
    private var saysShow: Bool {
        content.isPreview ? vocabulary.saysTickets : content.saysTickets
    }

    public init(
        content: SessionDetailContent,
        booking: SessionDetailBooking?,
        showsHeading: Bool,
        onHeadingVisibilityChange: ((Bool) -> Void)? = nil,
        coverTopInset: CGFloat = 0,
        coverStretches: Bool = false,
        coverDrifts: Bool = true,
        headingBarBottom: CGFloat? = nil,
        gutter: CGFloat = SessionsSpacing.lg,
        isWorking: Bool,
        actionError: String?,
        management: BookingManagementModel?,
        onOpenInstructor: @escaping (SessionDetailContent.Instructor) -> Void,
        onOpenInstructorSchedule: ((SessionDetailContent.Instructor) -> Void)? = nil,
        onInviteGuest: @escaping () -> Void,
        onAcceptOffer: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onOpenAllDates: (() -> Void)? = nil,
        bookMore: BookMore? = nil,
        guests: [BookedGuest] = [],
        onGuestChanged: @escaping @MainActor () -> Void = {},
        business: BookingRowCard.Business? = nil,
        onBook: (() -> Void)? = nil
    ) {
        self.onBook = onBook
        self.business = business
        self.content = content
        self.booking = booking
        self.showsHeading = showsHeading
        self.onHeadingVisibilityChange = onHeadingVisibilityChange
        self.coverTopInset = coverTopInset
        self.coverStretches = coverStretches
        self.coverDrifts = coverDrifts
        self.headingBarBottom = headingBarBottom ?? coverTopInset
        self.gutter = gutter
        self.isWorking = isWorking
        self.actionError = actionError
        self.management = management
        self.onOpenInstructor = onOpenInstructor
        self.onOpenInstructorSchedule = onOpenInstructorSchedule
        self.onInviteGuest = onInviteGuest
        self.onAcceptOffer = onAcceptOffer
        self.onCancel = onCancel
        self.onOpenAllDates = onOpenAllDates
        self.bookMore = bookMore
        self.guests = guests
        self.onGuestChanged = onGuestChanged
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
            if let fixtureModel {
                SessionFixtureCover(model: fixtureModel)
            }

            if leadsWithPhoto {
                // The photo alone across the top, up under the bars, and the
                // title and when on the page under it, where they read on
                // any photo — the business home's profile header. A show's
                // one-sheet stands whole in the band in front of its photo,
                // blurred. Pulled, the photo stretches; scrolled, it drifts
                // and softens while the words lift off before the bar takes
                // the title.
                SessionPhotoCover(
                    art: bandArt,
                    placeholderURL: coverPlaceholderURL,
                    topInset: coverTopInset,
                    stretches: coverStretches && !reduceMotion,
                    drifts: coverDrifts && !reduceMotion,
                    mark: showsHeading ? SessionBandMark(business: business, poster: bandArt?.posterMark, headingBarBottom: headingBarBottom) : nil,
                    markInset: gutter
                )
                .padding(.horizontal, -gutter)
                if showsHeading {
                    heading
                }
            } else if showsHeading {
                heading
            }

            if booking?.status == .confirmed {
                // A held place: how many are left (or that it sold out) is
                // no longer the buyer's news, as on the web's booked page.
            } else if content.isPreview {
                // Whether there's room is the session query's to say.
                SkeletonText(characters: 10, font: SessionsTypography.caption)
            } else {
                AvailabilityTag(
                    availability: content.availability,
                    waitlistEnabled: content.waitlistEnabled,
                    hasOwnPlace: booking != nil
                )
            }

            // "Notify me about new sessions" is in the page's ⋯ menu
            // (`SessionMoreMenu`), as on the web and Android.

            if let booking, booking.status == .confirmed, !content.isPreview {
                // The room with the party's spots lit leads the booked view,
                // as the web's booked sheet does.
                BookedPartyMapArea(sessionId: content.id, management: management, guests: guests)
            }

            if let booking {
                BookingStatusCard(
                    status: booking.status,
                    bookedOn: booking.bookedOn,
                    calendarURL: booking.calendarURL,
                    googleCalendarURL: booking.googleCalendarURL,
                    // Guests can be added while the session is still upcoming.
                    canInviteGuest: (content.startAt ?? .distantFuture) > .now,
                    isWorking: isWorking,
                    // One flow reached two ways: a booking that can still
                    // grow, at a session that takes another guest, takes the
                    // guest itself, in Update booking with their place
                    // already added; otherwise the app books them on their own.
                    onInviteGuest: {
                        guard let management else { return onInviteGuest() }
                        Task {
                            if await !management.inviteGuest(sessionAvailability: content.availability) {
                                onInviteGuest()
                            }
                        }
                    },
                    onAcceptOffer: onAcceptOffer,
                    onCancel: onCancel,
                    management: management,
                    isPreview: content.isPreview,
                    confirmationCode: booking.confirmationCode,
                    timeline: booking.timeline,
                    cancelDetail: booking.cancelDetail
                )
                .payment(booking.payment)
                .guests(booking.status == .confirmed ? guests : [], saysSeats: content.saysTickets, onChanged: onGuestChanged)
                .checkInPlace(content.locationName.map {
                    SessionPlace(name: $0, address: content.locationAddress, latitude: content.latitude, longitude: content.longitude)
                })
                // A row's status draws at once; cancelling or accepting waits
                // for the booking itself.
                .disabled(content.isPreview)
            }

            // Booked only for others: their places still have a card, so
            // the page says who is coming and opens each receipt.
            if booking?.status != .confirmed, !guests.isEmpty, !content.isPreview {
                SessionsCard {
                    BookedGuestsStep(guests: guests, continues: false, saysSeats: content.saysTickets, onChanged: onGuestChanged, leads: true)
                }
                .transition(.sessionsCollapse)
            }

            if booking?.status == .confirmed {
                // Booked, the class is a reference: About leads the facts.
            } else if let description = content.description, !description.isEmpty {
                SessionDescriptionText(text: description) { showsDetails = true }
            } else if content.isPreview, !content.previewKnowsDetails {
                SkeletonText(characters: 40, font: SessionsTypography.rowSubtitle, lines: 4)
                    .accessibilityHidden(true)
            }

            if !facts.isEmpty {
                SessionFactList(facts: facts)
            }

            // Its own group: a fact list's rows carry their own padding, so the
            // bare ID line needs the same room before the next group's caption.
            AdmissionAgeFact(content.admissionAge)
                .padding(.bottom, content.admissionAge.minimumAge != nil ? SessionsSpacing.md : 0)

            // No "So far" section: what has happened (booked, paid) leads the
            // booked card's timeline instead.

            if !bookingMore.isEmpty {
                SessionFactGroup(label: nil) {
                    SessionFactList(facts: bookingMore)
                }
            }

            if content.datesLink != nil || (!content.instructors.isEmpty && !content.isPreview) || (bookMore != nil && !content.isPreview) {
                // "More like this", one group: more dates of the class, more
                // from each instructor and more from the business, each a
                // row of one size with its face — the business's mark, the
                // instructor's photo. Drawn from the first frame, so the page
                // never grows under the buyer.
                SessionMoreSection(
                    link: content.datesLink,
                    poster: content.bandArt(against: host.webOrigin)?.posterMark,
                    instructors: content.isPreview ? [] : content.instructors,
                    label: L10n.string("sessionDetail.moreLikeThis"),
                    business: business,
                    bookMore: content.isPreview ? nil : bookMore,
                    onOpenAllDates: onOpenAllDates,
                    onOpenInstructor: onOpenInstructorSchedule ?? onOpenInstructor,
                    sessionId: content.id,
                    timeZone: content.timeZone ?? .autoupdatingCurrent
                )
            } else if content.isPreview, content.previewReservesDatesLink {
                SessionFactList(facts: [SessionFact(
                    id: "dates",
                    systemImage: "calendar",
                    title: Text(String(format: L10n.string("sessionDetail.moreOf %@"), content.title)),
                    isPlaceholder: true
                )])
                .accessibilityHidden(true)
            }

            if let trailer = content.trailer {
                TrailerTile(link: trailer)
            }

            if let actionError {
                SessionsInlineError(actionError)
            }
        }
        .sessionsAnimation(value: actionError)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Drawn from the row while the session loads: VoiceOver hears that
        // it's loading, since the placeholders themselves are silent.
        .background(alignment: .top) {
            if content.isPreview {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityLabel(L10n.string("common.loading"))
            }
        }
        .sheet(isPresented: $showsDetails) {
            SessionDetailsSheet(content: content, facts: detailFacts, business: business) {
                showsDetails = false
                // The leader's own sheet, once this one has gone.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    openStaff()
                }
            }
            .environment(host)
        }
        .sheet(isPresented: $showsStaff) {
            SessionStaffListSheet(instructors: content.instructors) { tapped in
                showsStaff = false
                // Their own sheet, once this one has gone.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    onOpenInstructor(tapped)
                }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: content.isLeagueFixture ? content.id : nil) {
            guard content.isLeagueFixture else {
                fixtureModel = nil
                return
            }
            let model = fixtureModel?.fixtureId == content.id
                ? fixtureModel!
                : FixtureModel(host: host, fixtureId: content.id)
            fixtureModel = model
            await model.load()
        }
    }

    /// Whether the page leads with the activity's photo band, full-bleed —
    /// the container drops its top padding (and may run the photo under its
    /// bar). Every session takes the photo layout, a show's key art included.
    public static func leadsWithCover(_ content: SessionDetailContent) -> Bool {
        !content.isLeagueFixture && (content.coverImageURL != nil || content.posterImageURL != nil || content.previewHoldsCover)
    }

    /// The page opens on its band (or, for a preview that can't say, that
    /// band's place).
    private var leadsWithPhoto: Bool { Self.leadsWithCover(content) }

    /// What the band shows (``CoverBandArt``); nil holds its place.
    private var bandArt: CoverBandArt? {
        guard Self.leadsWithCover(content) else { return nil }
        return content.bandArt(against: host.webOrigin)
    }

    private var coverPlaceholderURL: URL? {
        content.coverPlaceholderURL?.resolvingAsset(against: host.webOrigin)
    }

    /// The day alone: the time row under it says start to end and how long.
    private var dateLine: String? {
        content.startAt.map { content.eventDateLine ?? $0.formatted(SessionsDateFormat.style(timeZone: content.timeZone ?? .autoupdatingCurrent).weekday(.wide).month(.wide).day()) }
    }

    /// The title, large, and when under it, the business's mark over the
    /// photo's foot (``SessionDetailHeading``) — the See more sheet opens on
    /// the same heading.
    private var heading: some View {
        SessionDetailHeading(
            content: content,
            business: business,
            overPhoto: leadsWithPhoto,
            headingBarBottom: headingBarBottom,
            onOpenStaff: openStaff,
            onVisibilityChange: onHeadingVisibilityChange,
            onPeekInstructor: onOpenInstructor
        )
    }

    /// One leader opens their profile; several, a sheet of them all.
    private func openStaff() {
        if content.instructors.count == 1, let only = content.instructors.first {
            onOpenInstructor(only)
        } else {
            showsStaff = true
        }
    }

    /// The business mark's size in the heading.
    static let markSize: CGFloat = 52
    /// From the mark's top to the title's: the mark and its 3pt ring, the
    /// space under it and the stack's spacing.
    static let markToTitle: CGFloat = markSize + 6 + SessionsSpacing.xs * 2
    /// How far the heading climbs while it fades under the bar: short, so
    /// it has gone by the time the bar's pill names the session.
    static let headingFadeSpan: CGFloat = 56

    /// The facts list's rows. Booked, the class is a reference: "About this
    /// class" leads, its details a sheet away, with start to end and how
    /// long under it ("10:00 PM – 6:00 AM · 8 hours", the web's About row
    /// with the times its heading carries); where it is stays only when the
    /// booked card's door step doesn't already show the place. Otherwise
    /// what it costs, how long, where. A preview holds the price's row,
    /// which only the session query can fill.
    private var facts: [SessionFact] {
        guard booking?.status == .confirmed else { return detailFacts + seeMore }
        var facts: [SessionFact] = [SessionFact(
            id: "about",
            systemImage: "info.circle",
            title: Text(L10n.string(saysShow ? "sessionDetail.aboutThisShow" : "sessionDetail.aboutThisClass")),
            subtitle: SessionFact.timeLine(start: content.startAt, end: content.endAt, timeZone: content.timeZone),
            // Drawn from the preview on (inert until it loads), so the
            // description never swaps for the row under the buyer.
            action: content.isPreview ? nil : { showsDetails = true },
            peek: content.isPreview ? nil : AnyView(SessionAboutPeek(
                title: content.title,
                when: SessionDetailHeading.dateLine(content),
                description: content.description,
                coverURL: content.isLeagueFixture ? nil : content.coverImageURL?.resolvingAsset(against: host.webOrigin),
                coverThumbHash: content.coverThumbHash
            )),
            // The peek shows the class itself; its action says what a tap
            // does ("See more"), never "About this show" over a class.
            peekActionTitle: L10n.string("sessionDetail.seeMore")
        )]
        facts += detailFacts.filter { fact in
            switch fact.id {
            case "time", "duration": return false
            case "place": return !cardShowsPlace
            default: return true
            }
        }
        return facts
    }

    /// Whether the booked card's door step draws the place, map and address:
    /// then the page says where once, there.
    private var cardShowsPlace: Bool {
        guard let booking, booking.status == .confirmed, !content.isPreview, content.locationName != nil else { return false }
        return booking.timeline.contains { $0.kind == .checkIn }
    }

    /// What the details sheet adds that the page doesn't ("Lineup · Details").
    private var seeMore: [SessionFact] {
        guard !content.isPreview, SessionDetailsSheetParts.hasMore(content) else { return [] }
        return [SessionFact(
            id: "see-more",
            systemImage: "ellipsis",
            title: Text(L10n.string("sessionDetail.seeMore")),
            subtitle: SessionDetailsSheetParts.parts(content).joined(separator: " · "),
            action: { showsDetails = true },
            // A way into more, not a fact: quiet, as the web's See more is.
            isSubdued: true
        )]
    }

    /// Every detail row, for the details sheet (and an unbooked page, before
    /// its See more): what it costs, how long, where.
    private var detailFacts: [SessionFact] {
        var facts: [SessionFact] = []
        // A confirmed place shows what it cost the buyer on the booked card,
        // not the price as though it were still owed — the web booking
        // page's "Paid $54.62". Booked, the price is no longer the buyer's to
        // weigh, paid or not.
        if booking?.status == .confirmed {
            // On the booked card's timeline.
        } else if let price = content.price {
            facts.append(.price(price, onBook: content.isPreview ? nil : onBook))
        } else if content.isPreview {
            // Two lines, as every loaded price row has (how to pay, or what
            // the price is per), so the row keeps its height when it lands.
            facts.append(SessionFact(id: "price", systemImage: "banknote", title: Text(verbatim: "$00.00"), subtitle: "Per person", isPlaceholder: true))
        }
        if let time = SessionFact.time(start: content.startAt, end: content.endAt, timeZone: content.timeZone), content.eventDateLine == nil {
            facts.append(time)
        } else if let duration = SessionFact.duration(start: content.startAt, end: content.endAt) {
            facts.append(duration)
        }
        if let name = content.locationName {
            var place = SessionPlace(
                name: name,
                address: content.locationAddress,
                latitude: content.latitude,
                longitude: content.longitude
            ).fact(openURL: openURL)
            // A preview's rows wait for the session before they act.
            if content.isPreview { place.action = nil; place.menu = [] }
            facts.append(place)
        }
        return facts
    }

    /// A booking's own next step, before More: Get more tickets on a
    /// ticketed order that can still grow — the web booked page's card.
    private var bookingMore: [SessionFact] {
        guard let booking, booking.status == .confirmed, !content.isPreview else { return [] }
        var facts: [SessionFact] = []
        if booking.sellsTickets, let management, management.canUpdate {
            facts.append(SessionFact(
                id: "more-tickets",
                systemImage: "ticket",
                title: Text(L10n.string("sessionDetail.getMoreTickets")),
                subtitle: Self.moreTicketsSubtitle(onSpotMap: management.onSpotMap),
                // Already holding one new ticket, as the web's
                // `moreTicketsSheet`: the fast way to get a friend in.
                action: { management.openUpdate(addingGuest: true) }
            ))
        }
        // More from the business is in the More group, with the rest.
        return facts
    }

    /// Under "Get more tickets": a seat map's order adds seats, a
    /// general-admission night's adds tickets.
    static func moreTicketsSubtitle(onSpotMap: Bool) -> String {
        L10n.string(onSpotMap ? "sessionDetail.getMoreTicketsSubtitle" : "sessionDetail.getMoreTicketsSubtitleTickets")
    }

    /// "Tuesday, October 21 · 12:00 PM – 1:00 PM".
    static func dateLine(start: Date, end: Date?) -> String {
        let day = start.formatted(Date.FormatStyle(locale: SessionsDateFormat.locale).weekday(.wide).month(.wide).day())
        return "\(day) · \(SessionsDateFormat.timeRange(start: start, end: end))"
    }

}

/// The mark that rides over a band's foot: a show's one-sheet
/// (``CoverBandPosterMark``) where it has key art, else the business's
/// avatar. The band draws it (``SessionPhotoCover``'s `mark`), so it sits
/// against the band's own foot on every page: whichever it is, its foot hangs
/// ``footBelowBand`` — half the avatar's height — below the band's, the
/// avatar centred on the foot and the poster's foot on the same line. It
/// lifts off as it nears the bar, leaving with the title under it. The
/// session page, its See more sheet, the production page and its details
/// sheet all draw it.
struct SessionBandMark: View {
    let business: BookingRowCard.Business?
    let poster: BookingRowCard.Cover?
    /// The foot of whatever floats over the page's top; zero for none.
    let headingBarBottom: CGFloat

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The avatar's height with its ring.
    static let avatarHeight = SessionDetailBody.markSize + 6
    /// How far every mark's foot hangs below the band's: half the avatar.
    static let footBelowBand = avatarHeight / 2
    static let posterHeight = CoverBandPosterMark.height + 2 * CoverBandPosterMark.ring

    /// Whether there is a mark to draw.
    var isEmpty: Bool { poster == nil && business == nil }

    var body: some View {
        if let poster {
            mark(height: Self.posterHeight) {
                CoverBandPosterMark(poster)
            }
        } else if let business {
            mark(height: Self.avatarHeight) {
                Avatar(
                    name: business.name,
                    url: business.iconURL,
                    thumbHash: business.iconThumbHash,
                    size: SessionDetailBody.markSize,
                    rounded: true,
                    brandFill: true
                )
                .padding(3)
                .background(brand.surfaceSecondaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.md + 3, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            }
            .accessibilityLabel(business.name)
        }
    }

    private func mark(height: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            // It starts to go as it reaches the bar but leaves with the
            // title under it, gone as the bar takes the title — so the
            // heading never reads as a name that has lost its mark.
            .coverWordsScrollFade(enabled: headingBarBottom > 0, fadeOnly: reduceMotion, barBottom: headingBarBottom, span: SessionDetailBody.headingFadeSpan, trailing: height + SessionsSpacing.xs * 2)
    }
}

/// The mark's place at a heading's top. Under a band, the band draws the mark
/// (``SessionBandMark``) and the heading keeps clear of the part that hangs
/// below the band's foot, the same room for a poster as for an avatar; with
/// no band, the mark sits above the title.
struct SessionHeadingMark: View {
    let business: BookingRowCard.Business?
    let poster: BookingRowCard.Cover?
    /// Under a band: the band draws the mark.
    let overPhoto: Bool
    /// The foot of whatever floats over the page's top; zero for none.
    let headingBarBottom: CGFloat

    /// The room under a band's foot that the hanging mark takes, less the
    /// page's spacing between the band and the heading, plus the mark's own
    /// space before the title.
    static let roomUnderBand = SessionBandMark.footBelowBand - SessionsSpacing.lg + SessionsSpacing.xs

    var body: some View {
        let mark = SessionBandMark(business: business, poster: poster, headingBarBottom: headingBarBottom)
        if mark.isEmpty {
            EmptyView()
        } else if overPhoto {
            Color.clear
                .frame(height: Self.roomUnderBand)
                .accessibilityHidden(true)
        } else {
            mark.padding(.bottom, SessionsSpacing.xs)
        }
    }
}

/// A session's heading: the business's mark riding over the photo's foot
/// (above the title without a photo), the title large, and the day and time
/// with who leads it beside them — the web's hero text. The page and its See
/// more sheet open on it alike. A preview that doesn't know them yet (a link
/// that carried only the id) holds their lines at their real sizes.
struct SessionDetailHeading: View {
    let content: SessionDetailContent
    let business: BookingRowCard.Business?
    /// Under a cropped photo: the mark rides up over its foot.
    let overPhoto: Bool
    /// The foot of whatever floats over the page's top, where the words
    /// lift off; zero for none.
    let headingBarBottom: CGFloat
    /// The staff chip: one leader's profile, or all of them.
    let onOpenStaff: () -> Void
    var onVisibilityChange: ((Bool) -> Void)? = nil
    /// A press and hold on the staff chip peeks at who leads it
    /// (``StaffPeekModifier``), each one's profile a tap of its menu away;
    /// nil leaves the chip with its tap alone.
    var onPeekInstructor: ((SessionDetailContent.Instructor) -> Void)? = nil

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The heading has handed the title to the bar: it finishes fading out,
    /// so the title never reads twice, sharp in the bar and a smear below it.
    @State private var headingHandedOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            SessionHeadingMark(
                business: business,
                poster: content.bandArt(against: host.webOrigin)?.posterMark,
                overPhoto: overPhoto,
                headingBarBottom: headingBarBottom
            )
            titleBlock
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The title, and the day and who leads it under it: what the bar's
    /// pill (or a card's header) says in small once it has scrolled away.
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            if content.title.isEmpty, content.isPreview {
                SkeletonText(characters: 16, font: SessionsTypography.heroTitle)
            } else {
                Text(content.title)
                    .font(SessionsTypography.heroTitle)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
            }
            // The day, and who leads it beside it — one line where it fits.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SessionsSpacing.md) {
                    dateText(wraps: false)
                    staffChip
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    dateText(wraps: true)
                    staffChip
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Under a photo that runs up under the bar, the words lift off as
        // they near it (the fade alone under Reduce Motion), and the bar
        // takes the title once the title is half under it — measured on
        // the title itself, not the mark above it, so the bar never names
        // the session while its title is still in plain view.
        .coverWordsScrollFade(enabled: headingBarBottom > 0, fadeOnly: reduceMotion, barBottom: headingBarBottom, span: SessionDetailBody.headingFadeSpan)
        .opacity(headingHandedOff && headingBarBottom > 0 ? 0 : 1)
        .animation(.easeOut(duration: 0.18), value: headingHandedOff)
        .modifier(HeadingVisibility(barBottom: headingBarBottom) { visible in
            headingHandedOff = !visible
            onVisibilityChange?(visible)
        })
    }

    /// The day and the start time ("Thursday, December 10 · 7:00 PM"), so
    /// the hour is in view beside Book however tall the photo; a one-off's
    /// own date line as it is.
    private var dateLineText: String? { Self.dateLine(content) }

    /// ``dateLineText`` for a content, for the About peek beside the page.
    static func dateLine(_ content: SessionDetailContent) -> String? {
        guard let startAt = content.startAt else { return nil }
        if let line = content.eventDateLine { return line }
        let zone = content.timeZone ?? .autoupdatingCurrent
        let day = startAt.formatted(SessionsDateFormat.style(timeZone: zone).weekday(.wide).month(.wide).day())
        return "\(day) · \(SessionsDateFormat.time(startAt, timeZone: zone))"
    }

    @ViewBuilder
    private func dateText(wraps: Bool) -> some View {
        if let line = dateLineText {
            Text(line)
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                // Beside the chip it keeps one line (the stack takes over
                // when it doesn't fit); stacked, it wraps at large sizes.
                .fixedSize(horizontal: !wraps, vertical: wraps)
        } else if content.isPreview {
            SkeletonText(characters: 22, font: SessionsTypography.rowSubtitle)
        }
    }

    /// Who leads it, as one small chip beside the day: their faces and
    /// names. One opens their profile; several, a sheet of them all. A
    /// preview whose row didn't say holds its place.
    @ViewBuilder
    private var staffChip: some View {
        if !content.instructors.isEmpty {
            SessionStaffCompactChip(instructors: content.instructors, onOpen: onOpenStaff)
                .disabled(content.isPreview && content.instructors.isEmpty)
                .modifier(StaffPeekModifier(
                    instructors: content.instructors,
                    sessionId: content.id,
                    timeZone: content.timeZone ?? .autoupdatingCurrent,
                    isEnabled: !content.isPreview && onPeekInstructor != nil,
                    onOpen: { onPeekInstructor?($0) }
                ))
        } else if content.isPreview, !content.previewKnowsDetails {
            SessionStaffCompactChip.placeholder
        }
    }

    /// Whether the heading is on screen. Under a cover that runs up under
    /// the bar, the scroll view counts the strip behind the bar as visible:
    /// there the heading counts as gone once it is half faded under the bar
    /// (``coverWordsFadeProgress``), so the bar's title takes over just as
    /// the words leave — the business home's handoff.
    /// The production page's heading hands off the same way.
    struct HeadingVisibility: ViewModifier {
        let barBottom: CGFloat
        let onChange: ((Bool) -> Void)?

        func body(content: Content) -> some View {
            if barBottom > 0 {
                content.onGeometryChange(for: Bool.self) { proxy in
                    coverWordsFadeProgress(proxy.frame(in: .scrollView(axis: .vertical)), barBottom: barBottom, span: SessionDetailBody.headingFadeSpan) < 0.5
                } action: { visible in
                    onChange?(visible)
                }
            } else {
                content.onScrollVisibilityChange(threshold: 0.2) { visible in
                    onChange?(visible)
                }
            }
        }
    }

}

/// Where to go from this one date, as a group of its own after what this
/// session is: more of the class ("More Sunrise Flow" — its schedule;
/// "All performances" of a show — the production page over the session), and
/// more from each instructor (their sheet, with their next sessions).
private struct SessionMoreSection: View {
    let link: SessionDetailContent.DatesLink?
    /// A show's key art: its "All performances" row leads with it in place
    /// of the business's mark, as the web's does.
    var poster: BookingRowCard.Cover? = nil
    let instructors: [SessionDetailContent.Instructor]
    /// The booking's own rows, ahead of the rest.
    var leading: [SessionFact] = []
    /// "More", over a booking's group.
    var label: String? = nil
    /// The business, whose mark leads its rows (the class's dates, its own).
    var business: BookingRowCard.Business? = nil
    /// More from the business: its schedule.
    var bookMore: SessionDetailBody.BookMore? = nil
    let onOpenAllDates: (() -> Void)?
    let onOpenInstructor: (SessionDetailContent.Instructor) -> Void
    /// The session the page is about, and its clock: an instructor row's
    /// peek lists their sessions after this one.
    let sessionId: ID
    let timeZone: TimeZone

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.openURL) private var openURL
    @State private var production: Production?
    @State private var finding = false

    var body: some View {
        SessionFactGroup(label: label) {
            SessionFactList(facts: leading + facts)
        }
            .sheet(item: $production) { production in
                NavigationStack {
                    ProductionView(production: production)
                        .verticalsDestinations()
                        .toolbar {
                            SessionsCloseToolbarItem { self.production = nil }
                        }
                }
                .environment(host)
                .brandedSheet(brand)
            }
    }

    private var facts: [SessionFact] {
        var facts: [SessionFact] = []
        if let link {
            facts.append(SessionFact(
                id: "dates",
                systemImage: "calendar",
                title: Text(title(link)),
                action: { open(link) },
                accessibilityLabel: accessibilityTitle(link),
                isWorking: finding,
                leading: link.kind == .performances ? posterFace ?? businessMark : businessMark
            ))
        }
        for instructor in instructors {
            facts.append(SessionFact(
                id: "staff-\(instructor.id.rawValue)",
                systemImage: "person",
                title: Text(String(format: L10n.string("sessionDetail.moreFrom %@"), instructor.name)),
                action: { onOpenInstructor(instructor) },
                leading: AnyView(
                    Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: Self.faceSize)
                ),
                peek: AnyView(StaffPeek(instructors: [instructor], sessionId: sessionId, timeZone: timeZone, host: host))
            ))
        }
        if let bookMore {
            facts.append(SessionFact(
                id: "book-more",
                systemImage: "calendar.badge.plus",
                title: Text(String(format: L10n.string("sessionDetail.moreFromBusiness %@"), bookMore.businessName)),
                action: bookMore.action,
                leading: businessMark
            ))
        }
        return facts
    }

    /// Every row's face, one size: an instructor's photo, the business's mark.
    static let faceSize: CGFloat = 28

    /// A show's one-sheet, small, upright and square-cornered, in the row's
    /// face column; nil without key art.
    private var posterFace: AnyView? {
        poster.map { poster in
            AnyView(
                SessionCoverArt(poster, pointSize: 42)
                    .frame(width: Self.faceSize, height: Self.faceSize * 3 / 2)
                    .clipped()
                    .accessibilityHidden(true)
            )
        }
    }

    /// The business's mark, for its rows; nil keeps the row's symbol.
    private var businessMark: AnyView? {
        business.map { business in
            AnyView(
                Avatar(name: business.name, url: business.iconURL, thumbHash: business.iconThumbHash, size: Self.faceSize, rounded: true, brandFill: true)
            )
        }
    }

    private func title(_ link: SessionDetailContent.DatesLink) -> String {
        switch link.kind {
        case .performances: L10n.string("session.allPerformances")
        case .dates: String(format: L10n.string("sessionDetail.moreOf %@"), link.activityName)
        }
    }

    /// A show's row names the show for VoiceOver; a class's already does.
    private func accessibilityTitle(_ link: SessionDetailContent.DatesLink) -> String? {
        switch link.kind {
        case .performances: String(format: L10n.string("session.allPerformances.label %@"), link.activityName)
        case .dates: nil
        }
    }

    private func open(_ link: SessionDetailContent.DatesLink) {
        switch link.kind {
        case .dates:
            if let onOpenAllDates {
                onOpenAllDates()
            } else if let url = link.url {
                openURL(url)
            }
        case .performances:
            finding = true
            Task {
                defer { finding = false }
                // The home block is where the app holds a show's run; a show
                // it doesn't list has its page.
                let showtimes = ShowtimesSectionModel(host: host, handle: link.handle)
                await showtimes.load()
                let found = showtimes.blocks
                    .flatMap { $0.nowPlaying + $0.comingSoon }
                    .first { $0.id == link.activityId }
                if let found {
                    production = found
                } else if let url = link.url {
                    openURL(url)
                }
            }
        }
    }
}

/// A fact list under a small caption ("So far", "More"), as the web booked
/// page labels its groups; no caption draws the list alone.
private struct SessionFactGroup<Content: View>: View {
    let label: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if let label {
                Text(label)
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }
}

/// The height of a session page's photo band (``SessionPhotoCover``), for
/// the band itself and for anything that makes room for it (the page's
/// scroll runway): 3:2 of the width, `topInset` included — the shape covers
/// are uploaded at (`COVER_ASPECT` in `packages/core/cover-image.ts`) — or
/// 16:9 from 600pt wide (an iPad, a phone on its side; `COVER_WIDE_ASPECT`),
/// never leaving less than 120pt of photo below the bar. Android's
/// `sessionCoverBand` draws the same band.
public enum SessionCoverBand {
    public static let aspect: CGFloat = 3 / 2
    public static let wideAspect: CGFloat = 16 / 9
    public static let wideFromWidth: CGFloat = 600
    public static let minimumClearHeight: CGFloat = 120

    public static func height(width: CGFloat, topInset: CGFloat) -> CGFloat {
        let aspect = width >= wideFromWidth ? wideAspect : aspect
        return max(width / aspect, topInset + minimumClearHeight)
    }
}

/// The activity's photo band across the top of its page, edge to edge, as
/// the web's session sheet leads with it, over the photo's ThumbHash and the
/// row's own smaller copy while it loads; a show's one-sheet stands whole in
/// it in front of its photo, blurred (``CoverBandArtView``). The title and
/// when sit on the page under it. With no art (a preview that can't say
/// whether there's a photo) it holds the band.
///
/// The band is 3:2 of the page's width *including* what runs up under the
/// status bar and the bar's buttons — the shape covers are uploaded at
/// (`packages/core/cover-image.ts`), so a phone shows the whole photo with
/// the buttons floating on its top, and the header stays short. From 600pt
/// wide it takes 16:9, as the web's desktop card does (``SessionCoverBand``).
struct SessionPhotoCover: View {
    let art: CoverBandArt?
    var placeholderURL: URL? = nil
    var topInset: CGFloat = 0
    /// What rides over the band's foot (the heading's mark), at
    /// `markInset` from its leading edge — the page's margin.
    var mark: SessionBandMark? = nil
    var markInset: CGFloat = SessionsSpacing.lg
    /// Grows up from its foot on a pull past the page's top.
    var stretches = false
    /// Drifts, softens and dims as the page scrolls away.
    var drifts = false

    @Environment(\.brandTheme) private var brand
    @State private var wide = false

    /// A photo alone (a product's), cropped to the band.
    init(url: URL?, placeholderURL: URL? = nil, thumbHash: String?, topInset: CGFloat = 0, stretches: Bool = false, drifts: Bool = false) {
        self.init(
            art: url.map { .photo(BookingRowCard.Cover(url: $0, thumbHash: thumbHash)) },
            placeholderURL: placeholderURL,
            topInset: topInset,
            stretches: stretches,
            drifts: drifts
        )
    }

    init(art: CoverBandArt?, placeholderURL: URL? = nil, topInset: CGFloat = 0, stretches: Bool = false, drifts: Bool = false, mark: SessionBandMark? = nil, markInset: CGFloat = SessionsSpacing.lg) {
        self.art = art
        self.placeholderURL = placeholderURL
        self.topInset = topInset
        self.mark = mark
        self.markInset = markInset
        self.stretches = stretches
        self.drifts = drifts
    }

    var body: some View {
        cropped
    }

    private var cropped: some View {
        Color.clear
            .aspectRatio(wide ? SessionCoverBand.wideAspect : SessionCoverBand.aspect, contentMode: .fit)
            .frame(maxWidth: .infinity, minHeight: topInset + SessionCoverBand.minimumClearHeight)
            // 16:9 from 600pt wide, measured rather than read off the size
            // class, so an iPhone on its side takes it as Android's does.
            .onGeometryChange(for: Bool.self) { $0.size.width >= SessionCoverBand.wideFromWidth } action: { wide = $0 }
            // Behind, not beside: the photo takes the band's size rather
            // than widening the page with its own.
            .background {
                photo
                    // Held to the band: a filled photo (or the row's copy
                    // under it) of another shape would otherwise size the
                    // art past the band, the clip below would follow it,
                    // and the photo would run on under the business's mark,
                    // which hangs half off the band's real foot.
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .coverParallax(drifts)
                    .coverStretch(stretches)
                    // Open at the top, so the stretch can grow past it.
                    .clipShape(CoverClipShape())
                    .accessibilityHidden(true)
            }
            // The mark against the band's own foot, so it hangs the same on
            // every page whatever the band's height: its foot
            // ``SessionBandMark/footBelowBand`` below the band's.
            .overlay(alignment: .bottomLeading) {
                if let mark, !mark.isEmpty {
                    mark
                        .padding(.leading, markInset)
                        .offset(y: SessionBandMark.footBelowBand)
                }
            }
    }

    @ViewBuilder
    private var photo: some View {
        if let art {
            CoverBandArtView(
                art,
                pointSize: 480,
                placeholder: placeholderURL.flatMap { url in
                    guard case .photo(let photo) = art else { return nil }
                    return BookingRowCard.Cover(url: url, thumbHash: photo.thumbHash)
                }
            )
        } else {
            // Whether there's a photo is the session's to say: its band,
            // in the page's placeholder ink.
            Rectangle()
                .fill(brand.placeholderFill)
                .skeletonShimmer()
        }
    }
}
