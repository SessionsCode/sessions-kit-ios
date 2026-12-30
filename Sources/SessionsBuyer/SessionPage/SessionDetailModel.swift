#if canImport(UIKit)
import Foundation
import SessionsAccount
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

@MainActor
@Observable
final class SessionDetailModel {
    var status: LoadStatus<Payload> = .idle
    var actionError: String?
    var isWorking: Bool = false

    /// Whether the view's `.task` should kick off a load: true before the first
    /// successful load and after a load that was *cancelled* mid-flight. The
    /// paged carousel constantly creates and recycles adjacent pages, which
    /// cancels their in-flight requests; `load()` reverts those to `.idle` so a
    /// reappearing page retries instead of sticking on an error screen.
    ///
    /// A page opened on its kept answer still loads once, to confirm it.
    var needsLoad: Bool {
        if case .idle = status { return true }
        if case .loaded = status { return !confirmed }
        return false
    }

    /// Whether the page on screen came from the network this time, not only
    /// from the kept answer.
    @ObservationIgnored private var confirmed = false

    struct Payload: Sendable, Hashable {
        var summary: Summary
        var myBooking: MyBooking?
        /// The places the viewer booked for others, live ones only, oldest first.
        var guests: [GuestBooking] = []
    }

    /// A place the viewer booked for somebody else: its own booking and order.
    struct GuestBooking: Sendable, Hashable {
        let id: ID
        /// Nil for a ticket guest who was never named.
        let name: String?
        let avatarURL: URL?
        let avatarThumbHash: String?
        let spotId: String?
        let spotLabel: String?
        let payment: BookingPayment
        let confirmationCode: String?
    }

    struct Summary: Sendable, Hashable {
        let id: ID
        let title: String
        let description: String?
        /// The price row that leads the facts, or nil for a free session.
        let price: SessionPrice?
        let startAt: DateTime?
        let endAt: DateTime?
        /// A one-off's own date line; nil keeps the long form.
        let eventDateLine: String?
        let locationName: String?
        let locationAddress: String?
        let latitude: Double?
        let longitude: Double?
        let instructors: [String]
        let instructorDetails: [BusinessCatalogModel.Instructor]
        let cost: Int
        let isCovered: Bool
        let webURL: URL?
        /// The link card a messaging app unfurls for `webURL`, which the
        /// Share sheet draws live. Its pictures are host-relative.
        var linkCard: SessionsLinkCardContent? = nil
        /// `Session.availability`: open, fewLeft, lastSpot or soldOut.
        let availability: String?
        /// Who performs: the session's own lineup, else the activity's.
        var lineup: Lineup? = nil
        /// The `sessions.trailer` link, as a tile.
        var trailer: VideoLink? = nil
        /// The Music app's playlist, a row in See more.
        var playlist: SessionDetailContent.Playlist? = nil
        let waitlistEnabled: Bool
        let calendarURL: URL?
        let googleCalendarURL: URL?
        /// The door age rule (the activity's age checked at the door), for the facts' chip.
        var admissionAge: AdmissionAge = .none
        /// The row out to the session's other dates: "All performances" or
        /// "All dates".
        var datesLink: SessionDetailContent.DatesLink?
        /// A league fixture: the page leads with the match.
        var isLeagueFixture = false
        /// The activity's cover photo, host-relative as the API sends it.
        var coverImageURL: URL? = nil
        var coverThumbHash: String? = nil
        /// A show's key art, host-relative: the band stands it whole in
        /// front of the cover. Nil for anything but a performance.
        var posterImageURL: URL? = nil
        var posterThumbHash: String? = nil
        var posterAspect: Double? = nil
        /// The business-mode publishable key from the session's
        /// `CardPaymentOption`, which a checkout for this session (registering,
        /// or accepting an offer) confirms with. Null when card payment isn't
        /// offered.
        let stripePublishableKey: String?
        /// The currency the price is in, for Siri and Spotlight.
        var currencyCode: String? = nil
        /// The class it is a date of, as Siri and Spotlight name it.
        var activityName: String? = nil
        /// The business's time zone, for the status card's dated rows.
        var timeZoneIdentifier: String? = nil
        /// The activity's catalog fields, for the details sheet's tiles.
        var metadata: [SessionDetailContent.MetadataTile] = []
        /// Until when cancelling is free, for the status card's timeline.
        var freeCancellationUntil: Date? = nil
        /// A performance: its timeline says "Show your tickets at the door".
        var saysTickets = false
        /// Sells a buyer-picked ticket type: with `saysTickets`, the pinned
        /// action reads "Get tickets", as the web sheet's does.
        var sellsTickets = false
        /// The business is in test mode and the booking goes away: the
        /// status card's timeline says it is a test.
        var testBooking: TestBookingFate? = nil
    }

    enum BookingStatusKind: String, Sendable, Hashable {
        case confirmed
        case waitlisted
        case offered
        case cancelled
        case unknown

        init(rawValue: String) {
            switch rawValue {
            case "confirmed": self = .confirmed
            case "waitlisted": self = .waitlisted
            case "offered": self = .offered
            case "cancelled": self = .cancelled
            default: self = .unknown
            }
        }
    }

    struct MyBooking: Sendable, Hashable {
        let id: ID
        /// How many places, for the door age rule's wording.
        let admissions: Int
        let status: BookingStatusKind
        let waitlistPosition: Int?
        let createdAt: Date?
        /// The booking's web page (`go.…/account/schedule/<id>`), for sharing and Siri; never opened from the card — Safari has no session.
        let detailURL: URL?
        /// What cancelling would do to the payment, for the confirmation.
        let cancellationPreview: CancellationPreview?
        let purchaseTotal: Int?
        let fundedByMembership: Bool
        /// What the buyer paid, for the money row in place of the list price.
        var payment: BookingPayment? = nil
        /// The booking's code, for the status card's chip.
        var confirmationCode: String? = nil
    }

    /// Indicates what should happen when the user taps the primary CTA.
    enum Action: Sendable {
        /// Present the booking form (free session or covered by a pass).
        case register
        /// Defer to Safari for paid, uncovered payment — opens `webURL`.
        case openInSafari(URL)
        /// Already booked → offer to cancel.
        case cancel(bookingId: ID)
        /// Sign-in required before registering.
        case signIn
    }

    private let client: GraphQLClient
    private let sessionId: ID
    let handle: String
    /// Who the payment sheet says is charging: the business, once the host
    /// knows its name.
    @ObservationIgnored var merchantName: String
    /// What the row this page was opened from knew about the session. Kept
    /// beside `status`, never as a `.loaded` stand-in: `needsLoad`, the
    /// primary action and Siri's entity all take `.loaded` as the real page.
    let preview: SessionDetailPreview?

    /// The row's preview while the session hasn't loaded (nor its kept page
    /// opened it); nil once there is a page or a failure to show.
    var shownPreview: SessionDetailPreview? { status.previewing(preview) }

    init(
        client: GraphQLClient,
        sessionId: ID,
        handle: String,
        merchantName: String = "Sessions",
        preview: SessionDetailPreview? = nil
    ) {
        self.client = client
        self.sessionId = sessionId
        self.handle = handle
        self.merchantName = merchantName
        self.preview = preview
        // Opens on the session as it was last time; the view's first `.task`
        // confirms it.
        if let cached = client.cached(PublicSessionDetailsQuery(variables: .init(id: sessionId.rawValue))),
           let payload = payload(from: cached) {
            status = .loaded(payload)
        }
    }

    func load() async {
        // A re-read keeps what's on screen: a skeleton here is what a booking
        // sheet leaving would reveal.
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await client.run(
                PublicSessionDetailsQuery(variables: .init(id: sessionId.rawValue))
            )
            guard let payload = payload(from: result) else {
                status = .failed(L10n.string("sessionDetail.notFound"))
                return
            }
            confirmed = true
            // The same page again (the kept one confirmed) redraws nothing.
            if case .loaded(let current) = status, current == payload { return }
            status = .loaded(payload)
        } catch {
            // A failed or cancelled re-read leaves what's on screen (the kept
            // page stays unconfirmed, so the next `.task` tries again).
            if case .loaded = status { return }
            // A cancelled request (URLError -999) isn't a real failure — it
            // fires when SwiftUI tears down this page's `.task` as the carousel
            // recycles it. Revert to `.idle` so the next `.task` retries rather
            // than leaving a permanent "Something went wrong".
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    /// The session's link card, from what the page loaded: the same inputs
    /// the og-image worker reads, in the business's own locale and time zone,
    /// so the Share sheet shows the card a message will unfurl. The title is
    /// the session's own name before its activity's, as the card's is.
    static func linkCard(for session: PublicSessionDetailsQuery.Data.Session) -> SessionsLinkCardContent? {
        guard let activity = session.activity, let business = activity.business, let name = business.name else {
            return nil
        }
        let sessionName = session.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let theming = Dictionary(
            (business.brand?.theming ?? []).map { ($0.name, $0.value) }, uniquingKeysWith: { _, last in last })
        func image(_ url: String?, _ width: Int?, _ height: Int?) -> SessionsLinkCardContent.Image? {
            guard let url = url.flatMap(URL.init(string:)), let width, let height else { return nil }
            return SessionsLinkCardContent.Image(url: url, width: width, height: height)
        }
        return SessionsLinkCardContent.session(
            theming: theming,
            businessName: name,
            handle: business.handle,
            iconURL: business.brand?.icon?.cardUrl.flatMap(URL.init(string:)),
            title: sessionName.isEmpty ? activity.name.trimmingCharacters(in: .whitespacesAndNewlines) : sessionName,
            startAt: session.startAt?.date,
            endAt: session.endAt?.date,
            timeZone: business.localization?.timezone.flatMap(TimeZone.init(identifier:)) ?? .current,
            // The reader's language: a business's own is staff-only.
            locale: Locale.current.language.languageCode?.identifier ?? "en",
            location: session.location.map {
                SessionsLinkCardContent.Location(name: $0.name, city: $0.addressCity, region: $0.addressRegion)
            },
            instructors: session.staff.map { staff in
                (name: staff.staffMember.name.full,
                 // The photo the page's staff row already loads.
                 avatarURL: staff.staffMember.profileImage?.url.flatMap(URL.init(string:)))
            },
            poster: activity.posterImage.flatMap { image($0.cardUrl, $0.width, $0.height) },
            // The photo the page already leads with, so the card's is a cache hit.
            cover: activity.coverImage.flatMap { image($0.url, $0.width, $0.height) }
        )
    }

    /// A performance's key art, which its band stands whole; any other
    /// activity's poster is not drawn (the web's `resolveSessionPoster`).
    private static func keyArt(
        of activity: PublicSessionDetailsQuery.Data.Session.Activity?
    ) -> PublicSessionDetailsQuery.Data.Session.Activity.PosterImage? {
        guard let activity, BusinessVocabulary.activityIsPerformance(type: activity.type) else { return nil }
        return activity.posterImage
    }

    /// The page for `result`; `nil` when the session isn't there.
    private func payload(from result: PublicSessionDetailsQuery.Data) -> Payload? {
        guard let session = result.session else { return nil }
        let title = session.name
            ?? session.activity?.name
            ?? L10n.string("sessionDetail.untitled")
        let instructors = session.staff.map { $0.staffMember.name.full }
        let instructorDetails = session.staff.map { assignment in
            let member = assignment.staffMember
            return BusinessCatalogModel.Instructor(
                id: member.id,
                name: member.name.full,
                avatarURL: member.profileImage?.url.flatMap(URL.init(string:)),
                thumbHash: member.profileImage?.thumbhash,
                pronouns: member.pronouns,
                bio: member.bio,
                upcomingSessions: member.sessions.nodes.compactMap { node in
                    guard let startAt = node.startAt else { return nil }
                    return BusinessCatalogModel.StaffUpcomingSession(
                        id: node.id,
                        title: node.name ?? node.activity?.name ?? L10n.string("sessionDetail.untitled"),
                        startAt: startAt.date,
                        endAt: node.endAt?.date
                    )
                },
                role: assignment.role
            )
        }
        let summary = Summary(
            id: session.id,
            title: title,
            description: session.activity?.description,
            price: SessionPrice(
                tickets: (session.prices ?? [])
                    // Each priced per person; a group rate only counts when
                    // nothing is sold singly.
                    .filter { $0.selection == "chosen" && $0.onSale }
                    .map { QuotableTicket(amount: $0.effectiveAmount, quantityStep: $0.quantityStep) },
                tierPrice: session.activity?.individualRegistrationPriceTiers?.first?.priceCents,
                listPrice: session.activity?.price ?? session.cost,
                covered: session.paymentResolution?.covered ?? false,
                taxAddedAtCheckout: session.activity?.business?.taxAddedAtCheckout ?? false,
                currencyCode: session.activity?.business?.localization?.currency ?? "CAD",
                credit: session.paymentResolution?.credit,
                passesForSale: session.paymentResolution?.sellsPasses ?? false,
                unit: Self.priceUnit(type: session.activity?.type, structure: session.activity?.structure)
            ),
            startAt: session.startAt,
            endAt: session.endAt,
            eventDateLine: session.startAt.flatMap { start in
                EventDateLine.forOneOff(
                    activityType: session.activity?.type,
                    showtimeCount: session.activity?.showtimeCount,
                    start: start.date,
                    end: session.endAt?.date
                )
            },
            locationName: session.location?.name,
            locationAddress: session.location?.address,
            latitude: session.location?.latitude,
            longitude: session.location?.longitude,
            instructors: instructors,
            instructorDetails: instructorDetails,
            cost: session.cost,
            isCovered: session.paymentResolution?.covered ?? false,
            webURL: URL(string: session.url.go),
            linkCard: Self.linkCard(for: session),
            availability: session.availability,
            lineup: session.lineup,
            trailer: VideoLink.trailer(in: (session.metadata ?? []).map { (name: $0.name, values: $0.values) }),
            playlist: session.playlist.flatMap { SessionDetailContent.Playlist(service: $0.service, url: $0.url) },
            waitlistEnabled: session.registration.waitlist.enabled,
            calendarURL: session.calendar?.url.flatMap(URL.init(string:)),
            googleCalendarURL: session.calendar?.googleUrl.flatMap(URL.init(string:)),
            admissionAge: AdmissionAge(
                minimumAge: session.activity?.registration?.restrictions?.age?.minimumAge,
                checkedAtDoor: session.activity?.registration?.restrictions?.age?.checkedAtDoor
            ),
            datesLink: SessionDetailContent.DatesLink(
                activityId: session.activity?.id,
                activityName: session.activity?.name,
                type: session.activity?.type,
                isRecurring: session.activity?.isRecurring,
                url: session.activity?.url?.go.flatMap(URL.init(string:)),
                handle: handle,
                showtimeCount: session.activity?.showtimeCount
            ),
            isLeagueFixture: session.match?.isTwoSided == true,
            coverImageURL: session.activity?.coverImage?.url.flatMap(URL.init(string:)),
            coverThumbHash: session.activity?.coverImage?.thumbhash,
            posterImageURL: Self.keyArt(of: session.activity).flatMap { ($0.bandUrl ?? $0.cardUrl).flatMap(URL.init(string:)) },
            posterThumbHash: Self.keyArt(of: session.activity)?.thumbhash,
            posterAspect: Self.keyArt(of: session.activity).flatMap { art in
                guard let width = art.width, let height = art.height, height > 0 else { return nil }
                return Double(width) / Double(height)
            },
            stripePublishableKey: session.paymentResolution?.options
                .first { $0.typename == .card }?
                .stripePublishableKey,
            currencyCode: session.activity?.business?.localization?.currency,
            activityName: session.activity?.name,
            timeZoneIdentifier: session.activity?.business?.localization?.timezone,
            metadata: SessionDetailContent.MetadataTile.tiles((session.metadata ?? []).map { (name: $0.name, values: $0.values) }),
            freeCancellationUntil: session.freeCancellationUntil?.date,
            saysTickets: BusinessVocabulary.activitySaysTickets(type: session.activity?.type),
            sellsTickets: (session.prices ?? []).contains { $0.selection == "chosen" && $0.onSale },
            testBooking: TestBookingFate(testRecordClearing: session.activity?.business?.stripe?.testRecordClearing)
        )
        // `myBooking` is a held place; a queued or offered one is `myWaitlistBooking`.
        let myBooking = (session.myBooking ?? session.myWaitlistBooking).map {
            MyBooking(
                id: $0.id,
                admissions: $0.admissions ?? 1,
                status: BookingStatusKind(rawValue: $0.status),
                waitlistPosition: $0.waitlistPosition,
                createdAt: $0.createdAt?.date,
                detailURL: $0.url.flatMap { URL(string: $0.go) },
                cancellationPreview: $0.cancellationPreview?.model,
                purchaseTotal: $0.purchase?.total,
                fundedByMembership: $0.items.contains { $0.fundedBy?.kind == "membership" },
                payment: Self.payment(of: $0, sessionId: session.id.rawValue),
                confirmationCode: $0.confirmationCode?.nilIfBlank
            )
        }
        // A cancelled guest has no place left to show. A guest with no name
        // is an unnamed ticket, counted as one of "2 guests".
        let guests = (session.myGuestBookings ?? []).compactMap { guest -> GuestBooking? in
            guard guest.status != "cancelled" else { return nil }
            return GuestBooking(
                id: guest.id,
                name: guest.participant?.name?.nilIfBlank,
                avatarURL: guest.participant?.avatar?.url.flatMap(URL.init(string:)),
                avatarThumbHash: guest.participant?.avatar?.thumbhash,
                spotId: guest.spot?.id.rawValue,
                spotLabel: guest.spot?.label,
                payment: Self.payment(
                    purchase: guest.purchase, laterPurchases: [], items: guest.items,
                    paidAmount: guest.paidAmount, refundedAmount: guest.refundedAmount
                ),
                confirmationCode: guest.confirmationCode?.nilIfBlank
            )
        }
        return Payload(summary: summary, myBooking: myBooking, guests: guests)
    }

    /// What one admission of this activity is called, the unit its price is
    /// per — the web's `resolveActivityVocabulary(activity).admission`.
    nonisolated static func priceUnit(type: String?, structure: String?) -> SessionPriceUnit {
        let vocabulary = BusinessVocabulary(
            structures: structure.map { [$0] },
            activityTypes: type.map { [$0] }
        )
        switch vocabulary.admission {
        case .ticket: return .ticket
        case .player: return .player
        default: return .person
        }
    }

    /// What paid for the booking: every order's money, and the pass or
    /// membership a line was settled with.
    nonisolated static func payment(of booking: PublicSessionDetailsQuery.Data.Session.MyBooking, sessionId: String? = nil) -> BookingPayment {
        payment(
            purchase: booking.purchase, laterPurchases: booking.laterPurchases ?? [], items: booking.items,
            paidAmount: booking.paidAmount, refundedAmount: booking.refundedAmount, billsSession: sessionId
        )
    }

    /// What paid for a booking's orders and lines — the viewer's own or a
    /// guest's.
    nonisolated static func payment(
        purchase: PublicSessionDetailsQuery.Data.Session.MyBooking.Purchase?,
        laterPurchases: [PublicSessionDetailsQuery.Data.Session.MyBooking.Purchase],
        items: [PublicSessionDetailsQuery.Data.Session.MyBooking.BookingItem],
        paidAmount: Int? = nil,
        refundedAmount: Int? = nil,
        billsSession sessionId: String? = nil
    ) -> BookingPayment {
        let all = [purchase].compactMap { $0 } + laterPurchases
        let orders = all.map { order in
            BookingPayment.Order(
                total: order.total,
                balanceDue: order.balanceDue ?? 0,
                fundings: (order.fundings ?? []).map { .init(source: $0.source, amount: $0.amount) },
                refunded: (order.refunds ?? []).reduce(0) { $0 + $1.amount },
                cards: (order.cards ?? []).map { .init(brand: $0.brand, last4: $0.last4, wallet: $0.wallet, amount: $0.amount) }
            )
        }
        let credit = items.lazy.compactMap(\.fundedBy).first.flatMap { funded -> BookingPayment.Credit? in
            let art = funded.product?.featuredImage?.url.flatMap(URL.init(string:))
            switch funded.kind {
            case "membership": return .init(kind: .membership, name: funded.product?.name, artURL: art, entitlementId: funded.id)
            case "pass": return .init(kind: .pass, name: funded.product?.name, artURL: art, entitlementId: funded.id)
            default: return nil
            }
        }
        // The receipt to open beside "Paid $X": the booking's own order's, else
        // the first later one's. A pending checkout has nothing to receipt.
        let receiptLink = all.first { $0.status != "pending" && $0.receipt != nil }?.receipt?.url
        // The bill, only for the viewer's own booking (`billsSession`): the
        // web's account booking page draws it, a guest's place doesn't. An
        // order read without its lines has none to draw.
        let billOrders: [BookingBill.Order] = sessionId == nil ? [] : all.compactMap { order in
            guard let lines = order.items else { return nil }
            return BookingBill.Order(
                total: order.total,
                discountTotal: order.discountTotal ?? 0,
                taxTotal: order.taxTotal ?? 0,
                tipTotal: order.tipTotal ?? 0,
                donationTotal: order.donationTotal ?? 0,
                taxBreakdown: (order.taxBreakdown ?? []).map {
                    SeatAdditionBill.TaxLine(jurisdiction: $0.jurisdiction, amount: $0.amount, ratePartsPerMillion: $0.ratePartsPerMillion)
                },
                items: lines.map {
                    BookingBill.Order.Item(
                        id: $0.id.rawValue,
                        name: $0.name,
                        quantity: $0.quantity,
                        unitAmount: $0.unitAmount,
                        feeAmount: $0.feeAmount,
                        feeName: $0.feeName,
                        entitlementCreditAmount: $0.entitlementCreditAmount,
                        quantityStep: $0.price?.quantityStep ?? 1,
                        sessionId: $0.session?.id.rawValue
                    )
                }
            )
        }
        return BookingPayment(
            orders: orders,
            credit: credit,
            hasItems: !items.isEmpty,
            receiptLink: receiptLink,
            paid: paidAmount,
            refunded: refundedAmount,
            billOrders: billOrders,
            sessionId: sessionId
        )
    }

    /// Resolves the tap action for the primary CTA given the current auth
    /// state. Callers pass `isSignedIn` from `AppSession.currentUser != nil`.
    func primaryAction(isSignedIn: Bool) -> Action? {
        guard case .loaded(let payload) = status else { return nil }
        if let booking = payload.myBooking, booking.status != .cancelled {
            return .cancel(bookingId: booking.id)
        }
        if !isSignedIn {
            return .signIn
        }
        // Free, pass-covered, owned-product, and card-paid sessions all run
        // through the native booking flow now — `checkout` returns a
        // `CheckoutSession` when a card payment is required, which the
        // booking model settles with PaymentSheet. The Safari hand-off
        // (`openInSafari`) remains available as a fallback CTA.
        return .register
    }

    /// Accepts an offered place. Settles whatever the re-entered checkout owes
    /// with PaymentSheet, then reloads.
    func acceptOffer(ageRuleAccepted: Bool = false) async {
        guard case .loaded(let payload) = status,
              let booking = payload.myBooking else { return }
        isWorking = true
        actionError = nil
        defer { isWorking = false }
        do {
            let result = try await client.run(
                AcceptWaitlistOfferMutation(variables: .init(
                    booking: booking.id,
                    ageRuleAccepted: ageRuleAccepted ? true : nil
                ))
            )
            let coordinator = CheckoutCoordinator(
                client: client,
                publishableKey: payload.summary.stripePublishableKey,
                merchantName: merchantName
            )
            switch await coordinator.settle(result.acceptBookingOffer) {
            case .failed(let message):
                actionError = message
                return
            case .canceled:
                return
            case .completed:
                break
            }
            await load()
        } catch {
            actionError = error.sessionsFriendlyMessage
        }
    }

    /// Runs behind the confirmation sheet, which reports the outcome as a
    /// toast — so a failure throws rather than setting `actionError`.
    func cancelBooking() async throws {
        guard case .loaded(let payload) = status,
              let booking = payload.myBooking else { return }
        isWorking = true
        actionError = nil
        defer { isWorking = false }
        let result = try await client.run(
            CancelBookingMutation(variables: .init(booking: booking.id))
        )
        if let firstError = result.cancelBooking.errors.first {
            throw UserFacingError(firstError.message)
        }
        // Off the Lock Screen and the next-booking widget.
        BookingSurfaces.cancelled(sessionId: sessionId)
        // Read back what the server did rather than assuming the place is gone.
        await load()
    }
}

#endif
