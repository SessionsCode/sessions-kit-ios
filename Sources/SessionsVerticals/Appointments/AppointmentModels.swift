import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Projections

public struct BookableService: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let description: String?
    public let price: Int
    public let durationMinutes: Int
    public let isAddOn: Bool
}

public struct Practitioner: Identifiable, Sendable, Hashable {
    public let id: ID
    public let name: String
    public let imageURL: URL?
    public let thumbHash: String?
}

/// A pass or membership that can pay for the booking.
public struct BookingCreditOption: Identifiable, Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case pass, membership }

    public let id: ID
    public let name: String
    public let creditsRemaining: Int?
    public var kind: Kind = .pass
    /// What one place (or increment) costs on it.
    public var creditCost: Int = 1
    /// The pass or membership it was bought as, when the answer names it.
    public var productId: ID? = nil
    /// When the grant runs out, when the answer says.
    public var expiresAt: Date? = nil
    /// Its pass's or membership's artwork, for the booked card's tile.
    public var artURL: URL? = nil

    /// What `units` places spend: `creditCost` each, so three tickets on a
    /// one-credit pass are three credits.
    public func credits(for units: Int) -> Int {
        creditCost * max(1, units)
    }

    /// Whether it holds enough for `units` places (or increments). A nil
    /// balance is unlimited: a membership's covers any party, but an
    /// unlimited pass covers its holder's own place only — one place per
    /// booking, never a guest's — so it covers a party of `places` (which
    /// defaults to `units`) only when that is one.
    public func covers(units: Int, places: Int? = nil) -> Bool {
        guard let creditsRemaining else {
            return kind != .pass || max(1, places ?? units) <= 1
        }
        return creditsRemaining >= credits(for: units)
    }

    /// Whether it is an unlimited pass that will have expired by a class
    /// starting at `startsAt`. Checkout refuses one ("That class is after
    /// your pass expires"), so it isn't offered, as on the web
    /// (`passExpiresBy`). A pass whose clock starts at its first class has
    /// no expiry yet, and the server still checks it.
    public func lapses(before startsAt: Date?) -> Bool {
        guard PassHolding.isUnlimited(isPass: kind == .pass, creditsRemaining: creditsRemaining),
              let expiresAt, let startsAt else { return false }
        return startsAt.isAtOrAfter(expiresAt)
    }

    /// The options to offer for `units` places: one row per pass or
    /// membership, as the web's `mergeSameProductPaymentOptions`. Two grants of
    /// the same pass ("Drop-In Class", 3 left and 4 left) read as one row with
    /// their balances summed (7 left). The row spends the first grant that
    /// covers the party, in the server's order, which puts the soonest to
    /// lapse first, so the one that would run out goes first. A product none
    /// of whose grants covers the party isn't offered. `places` is how many
    /// people the booking seats, when that differs from `units` (an
    /// appointment's increments are one person's). `startsAt` is when the
    /// class starts: an unlimited pass gone by then isn't offered.
    public static func offered(_ options: [BookingCreditOption], units: Int, places: Int? = nil, startsAt: Date? = nil) -> [BookingCreditOption] {
        var order: [String] = []
        var groups: [String: [BookingCreditOption]] = [:]
        for option in options {
            // Without a product to group on, a grant is its own row.
            let key = option.productId.map { "\(option.kind):\($0.rawValue)" } ?? "entitlement:\(option.id.rawValue)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(option)
        }
        return order.compactMap { key in
            guard let grants = groups[key],
                  var spent = grants.first(where: { $0.covers(units: units, places: places) && !$0.lapses(before: startsAt) })
            else { return nil }
            guard grants.count > 1 else { return spent }
            // A nil balance is unlimited, and so is a row holding one.
            let balances = grants.map(\.creditsRemaining)
            spent = BookingCreditOption(
                id: spent.id,
                name: spent.name,
                creditsRemaining: balances.contains(where: { $0 == nil }) ? nil : balances.reduce(0) { $0 + ($1 ?? 0) },
                kind: spent.kind,
                creditCost: spent.creditCost,
                productId: spent.productId,
                expiresAt: spent.expiresAt
            )
            return spent
        }
    }
}

/// One activity a buyer can book a time for, as the web's booking chooser
/// reads it.
public struct BookableActivity: Identifiable, Sendable, Hashable {
    public enum PricingMode: Sendable, Hashable {
        /// Fixed-length services, priced per service.
        case services
        /// A span of increments, priced per increment.
        case duration
    }

    public let id: ID
    public let name: String
    public let description: String?
    public let imageURL: URL?
    public let businessId: ID
    public let businessName: String
    /// The business's mark, on the corner of the booking's summary card.
    public let businessIconURL: URL?
    public let businessIconThumbHash: String?
    /// Whether a signed-out buyer can book this as a guest.
    public let guestCheckout: GuestCheckoutPolicy
    let stripePublishableKey: String?
    /// `request` bookings wait for the business to approve them.
    public let requiresApproval: Bool
    public let acceptsTips: Bool
    /// The business collects payment later (`paymentCollection: manual`):
    /// nothing moves at booking, so no gift card is offered.
    public let defersPayment: Bool
    public let pricingMode: PricingMode
    public let incrementMinutes: Int
    public let minIncrements: Int
    public let pricePerIncrement: Int
    public let services: [BookableService]
    public let practitioners: [Practitioner]
    /// What the booking reserves: `staff`, `facility` or `location`.
    let fulfilledBy: String?
    public let locationName: String?
    /// The place's address, on the booked view's check-in step.
    public let locationAddress: String?
    let locationLatitude: Double?
    let locationLongitude: Double?
    public let creditOptions: [BookingCreditOption]
    let blocks: [RegistrationFormBlock]

    /// The practitioner the appointment is booked with: the lone one a
    /// staff-fulfilled activity lists. With several there's no pick on this
    /// surface and the server assigns. A room or location can list an
    /// instructor too, but its schedule isn't theirs, and checkout refuses a
    /// named practitioner on it ("That team member is no longer available").
    var bookedWith: Practitioner? {
        fulfilledBy == "staff" && practitioners.count == 1 ? practitioners[0] : nil
    }

    public var primaryServices: [BookableService] { services.filter { !$0.isAddOn } }
    public var addOns: [BookableService] { services.filter(\.isAddOn) }

    /// "From $45" (services) or "$40 per 30 min" (duration), as the web's
    /// chooser card summarises it.
    @MainActor
    func priceSummary(_ host: VerticalsHost) -> String? {
        switch pricingMode {
        case .services:
            guard let cheapest = primaryServices.map(\.price).min() else { return nil }
            return String(format: L10n.string("booking.fromPrice %@"), host.moneyOrFree(cheapest))
        case .duration:
            let minutes = incrementMinutes * max(minIncrements, 1)
            if pricePerIncrement == 0 {
                return String(format: L10n.string("booking.durationFree %lld"), minutes)
            }
            return String(
                format: L10n.string("booking.perIncrement %@ %lld"),
                host.money(pricePerIncrement),
                incrementMinutes
            )
        }
    }

    init(
        data: BusinessBookableActivitiesQuery.Data.Business.Activity,
        businessId: ID,
        businessName: String,
        businessIcon: BusinessBookableActivitiesQuery.Data.Business.Activity.Image? = nil,
        guestCheckout: GuestCheckoutPolicy = .disabled
    ) {
        id = data.id
        name = data.name
        description = data.description
        imageURL = data.coverImage?.url.flatMap(URL.init(string:))
        self.businessId = businessId
        self.businessName = businessName
        businessIconURL = businessIcon?.url.flatMap(URL.init(string:))
        businessIconThumbHash = businessIcon?.thumbhash
        self.guestCheckout = guestCheckout
        stripePublishableKey = data.stripePublishableKey
        requiresApproval = data.bookingMode == "request"
        acceptsTips = data.registration.acceptsTips
        defersPayment = data.registration.paymentCollection == "manual"
        let primary = data.bookingServices.contains { $0.kind == "primary" }
        pricingMode = data.bookingPricingMode == "services" && primary ? .services : .duration
        incrementMinutes = data.slotIncrementMinutes ?? 30
        minIncrements = data.minIncrements ?? 1
        pricePerIncrement = data.bookingPricePerIncrement ?? 0
        services = data.bookingServices
            .sorted { $0.sortOrder < $1.sortOrder }
            .map {
                BookableService(
                    id: $0.service.id,
                    name: $0.service.name,
                    description: $0.service.description,
                    price: $0.service.price,
                    durationMinutes: $0.service.durationMinutes,
                    isAddOn: $0.kind == "addOn"
                )
            }
        practitioners = data.staff.map {
            Practitioner(
                id: $0.staffMember.id,
                name: $0.staffMember.name.full,
                imageURL: $0.staffMember.profileImage?.url.flatMap(URL.init(string:)),
                thumbHash: $0.staffMember.profileImage?.thumbhash
            )
        }
        fulfilledBy = data.fulfilledBy
        locationName = data.availableLocations.first?.name
        locationAddress = data.availableLocations.first?.address?.nilIfBlank
        locationLatitude = data.availableLocations.first?.latitude
        locationLongitude = data.availableLocations.first?.longitude
        creditOptions = (data.bookingPaymentResolution?.options ?? []).compactMap { option in
            guard option.typename == "PassPaymentOption" || option.typename == "MembershipPaymentOption",
                  let entitlement = option.entitlement else { return nil }
            let name = option.pass?.name ?? option.membership?.name
            return BookingCreditOption(
                id: entitlement.id,
                name: name ?? L10n.string("booking.payment.credit"),
                creditsRemaining: entitlement.creditsRemaining,
                kind: option.typename == "PassPaymentOption" ? .pass : .membership,
                creditCost: option.creditCost ?? 1
            )
        }
        blocks = data.registrationBlocks.enumerated().compactMap {
            RegistrationFormBlock(index: $0.offset, data: $0.element)
        }
    }
}

// MARK: - Booking section

@MainActor
@Observable
public final class BookingSectionModel {
    public private(set) var status: LoadStatus<[BookableActivity]> = .idle
    /// A practitioner the list is narrowed to — the web's "Practitioner" filter.
    public var practitionerFilter: ID?

    private let host: VerticalsHost
    private let handle: String

    public init(host: VerticalsHost, handle: String) {
        self.host = host
        self.handle = handle
        // Opens on the services as they were last time; `load` refreshes them.
        if let cached = host.client.cached(BusinessBookableActivitiesQuery(variables: .init(handle: handle))) {
            status = .loaded(Self.activities(from: cached))
        }
    }

    public var activities: [BookableActivity] {
        if case .loaded(let activities) = status { return activities }
        return []
    }

    public var practitioners: [Practitioner] {
        var seen = Set<ID>()
        return activities.flatMap(\.practitioners).filter { seen.insert($0.id).inserted }
    }

    public var visibleActivities: [BookableActivity] {
        guard let practitionerFilter else { return activities }
        return activities.filter { $0.practitioners.contains { $0.id == practitionerFilter } }
    }

    public func load() async {
        if case .idle = status { status = .loading }
        do {
            let data = try await host.client.run(BusinessBookableActivitiesQuery(variables: .init(handle: handle)))
            status = .loaded(Self.activities(from: data))
        } catch {
            // A failed refresh keeps the services already on screen.
            if case .loaded = status { return }
            status = error.isCancellation ? .idle : .failed(error.sessionsFriendlyMessage)
        }
    }

    static func activities(from data: BusinessBookableActivitiesQuery.Data) -> [BookableActivity] {
        guard let business = data.business else { return [] }
        let guestCheckout = GuestCheckoutPolicy(
            enabled: business.guestCheckoutEnabled,
            siteKey: data.services?.botChallenge.siteKey
        )
        return business.bookableActivities.map {
            BookableActivity(
                data: $0,
                businessId: business.id,
                businessName: business.name,
                businessIcon: business.brand?.icon,
                guestCheckout: guestCheckout
            )
        }
    }
}

// MARK: - Booking

public struct BookingSlot: Identifiable, Sendable, Hashable {
    public let startAt: Date
    public let endAt: Date
    public let spotsRemaining: Int?
    public let capacity: Int?
    public var id: Date { startAt }
}

@MainActor
@Observable
public final class AppointmentBookingModel {
    public enum Phase: Sendable, Equatable {
        case choosing
        case submitting
        case booked(requested: Bool)

        var isBooked: Bool {
            if case .booked = self { return true }
            return false
        }
    }

    public let activity: BookableActivity
    public var primaryServiceId: ID? {
        didSet { if primaryServiceId != oldValue { reloadSlots() } }
    }
    public private(set) var addOnIds: Set<ID> = []
    public var selectedDay: Date {
        didSet {
            if !window.contains(selectedDay) { reloadSlots() }
        }
    }
    public private(set) var slots: [BookingSlot] = []
    /// The server's next opening past the loaded week.
    private var nextAvailabilityAfterWindow: Date?
    /// Where "Next available" goes when the selected day has no times: the
    /// first loaded opening after that day (a later dotted day in the strip),
    /// and only past the loaded week the server's next opening.
    public var nextAvailability: Date? {
        Self.nextOpening(after: selectedDay, slots: slots, afterWindow: nextAvailabilityAfterWindow)
    }
    public private(set) var isLoadingSlots = false
    public var selectedSlot: BookingSlot? {
        didSet { if selectedSlot != oldValue { schedulePreview() } }
    }

    /// The pass or membership paying for it, or nil for card (or a held
    /// gift card).
    public var creditId: ID? {
        didSet { schedulePreview() }
    }

    /// One way to pay, as the Pay with list draws it.
    public enum Payment: Hashable, Sendable {
        case card
        case credit(ID)
        /// A gift card the buyer holds here, spent by its code; the card
        /// takes what its balance leaves.
        case heldGiftCard
    }

    /// The buyer's gift cards here with a balance left, oldest first.
    public internal(set) var heldGiftCards: [HeldGiftCard] = []
    /// The buyer picked their card over the held gift card.
    private var declinedGiftCard = false

    /// Reads the gift cards the buyer holds here, then re-prices with the one
    /// that pays.
    public func loadHeldGiftCards() async {
        heldGiftCards = await host.heldGiftCards(at: activity.businessId)
        schedulePreview()
    }

    /// What the booking comes to before any gift card: the quote's total
    /// (tax and tip in), or the price and tip until it lands.
    var totalBeforeGiftCard: Int {
        preview?.total ?? basePrice + (tipAmount ?? 0)
    }

    /// The gift card the buyer holds here that this booking offers as a way
    /// to pay, or nil: signed out, none held, nothing to pay, or a booking
    /// paid later (no money moves at booking).
    public var heldGiftCard: HeldGiftCard? {
        guard host.isSignedIn, !checksOutAsGuest, !activity.defersPayment else { return nil }
        let total = totalBeforeGiftCard
        guard total > 0 else { return nil }
        return HeldGiftCard.preferred(heldGiftCards, total: total)
    }

    /// How the booking is paid right now: a pass or membership picked, else
    /// a held gift card (chosen until the buyer picks their card), else card.
    public var payment: Payment {
        if let creditId, creditOptions.contains(where: { $0.id == creditId }) { return .credit(creditId) }
        if heldGiftCard != nil, !declinedGiftCard { return .heldGiftCard }
        return .card
    }

    public func choosePayment(_ payment: Payment) {
        switch payment {
        case .card:
            declinedGiftCard = true
            creditId = nil
        case .credit(let id):
            creditId = id
        case .heldGiftCard:
            declinedGiftCard = false
            if creditId != nil { creditId = nil } else { schedulePreview() }
        }
    }

    /// What the card is charged beside the held gift card paying: the
    /// total past its balance. 0 while it covers it, or isn't paying.
    public var giftCardRemainder: Int {
        guard payment == .heldGiftCard, let card = heldGiftCard else { return 0 }
        return card.split(total: totalBeforeGiftCard).remainder
    }

    /// What the held gift card pays of the total while it is paying.
    public var giftCardCredit: Int {
        guard payment == .heldGiftCard, let card = heldGiftCard else { return 0 }
        return card.split(total: totalBeforeGiftCard).covered
    }

    /// The held gift card's row line: its last four and balance, or what it
    /// pays and what the card takes.
    public func heldGiftCardDetail(money: (Int) -> String) -> String? {
        heldGiftCard?.payDetail(total: totalBeforeGiftCard, money: money)
    }

    /// The gift card code the booking spends: the held card's, while it pays.
    var checkoutGiftCardCode: String? {
        payment == .heldGiftCard ? heldGiftCard?.code : nil
    }

    /// The slot increments the booking occupies — what a pass spends its
    /// `creditCost` on, once each.
    public var increments: Int {
        activity.increments(serviceMinutes: activity.pricingMode == .services ? durationMinutes : 0)
    }

    /// A pass or membership spends its `creditCost` for every increment the
    /// booking occupies — what the server debits — so it is offered only
    /// while it holds enough for all of them. A menu-priced booking takes no
    /// pass at all: the server offers none and checkout refuses one.
    public var creditOptions: [BookingCreditOption] {
        guard activity.pricingMode == .duration else { return [] }
        let units = increments
        // However many increments, an appointment seats one person.
        return BookingCreditOption.offered(activity.creditOptions, units: units, places: 1)
    }
    public var tipPercent: Int = 0 {
        didSet { schedulePreview() }
    }
    /// The business takes payments in test mode (every demo business).
    public var isTestMode: Bool { TestCard.isTestMode(publishableKey: activity.stripePublishableKey) }
    /// The test card Book pays with in test mode.
    public var testCard: TestCard = .success
    public let form: RegistrationForm
    private(set) var preview: PreviewAppointmentCheckoutQuery.Data.Preview?
    public private(set) var phase: Phase = .choosing
    /// Paid for but not yet fulfilled; the next submit only completes it.
    @ObservationIgnored private var paidPurchase: ID?
    public var error: String?

    /// A signed-out buyer's details, at a business that takes guests.
    public let guest: GuestBuyer?

    private let host: VerticalsHost
    @ObservationIgnored private var window: DateInterval
    @ObservationIgnored private var slotTask: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?

    public init(host: VerticalsHost, activity: BookableActivity, now: Date = Date()) {
        self.host = host
        self.activity = activity
        let today = Calendar.current.startOfDay(for: now)
        selectedDay = today
        window = DateInterval(start: today, duration: 7 * 86_400)
        primaryServiceId = activity.primaryServices.first?.id
        form = RegistrationForm(blocks: activity.blocks)
        guest = activity.guestCheckout.enabled ? GuestBuyer(siteKey: activity.guestCheckout.siteKey) : nil
    }

    /// Checking out as a guest: signed out, at a business that takes guests.
    public var checksOutAsGuest: Bool {
        !host.isSignedIn && guest != nil
    }

    /// The Sessions account offered on the booked view, to a buyer who booked
    /// as a guest: snapshotted as the booking lands. Nil for a signed-in one.
    public private(set) var guestAccountOffer: GuestAccountOffer?

    /// Whether the booked view offers the buyer their Sessions account:
    /// booked as a guest, and still signed out.
    public var showsCreateAccountOffer: Bool {
        phase.isBooked && guestAccountOffer?.isShown == true
    }

    // MARK: Services

    public func toggleAddOn(_ id: ID) {
        if addOnIds.contains(id) { addOnIds.remove(id) } else { addOnIds.insert(id) }
        reloadSlots()
    }

    private var serviceIds: [ID]? {
        guard activity.pricingMode == .services else { return nil }
        return [primaryServiceId].compactMap { $0 } + activity.addOns.map(\.id).filter(addOnIds.contains)
    }

    public var durationMinutes: Int {
        switch activity.pricingMode {
        case .services:
            let chosen = activity.services.filter { $0.id == primaryServiceId || addOnIds.contains($0.id) }
            return chosen.reduce(0) { $0 + $1.durationMinutes }
        case .duration:
            return activity.incrementMinutes * max(activity.minIncrements, 1)
        }
    }

    public var basePrice: Int {
        switch activity.pricingMode {
        case .services:
            return activity.services
                .filter { $0.id == primaryServiceId || addOnIds.contains($0.id) }
                .reduce(0) { $0 + $1.price }
        case .duration:
            return activity.pricePerIncrement * max(activity.minIncrements, 1)
        }
    }

    // MARK: Slots

    public var slotsForSelectedDay: [BookingSlot] {
        slots.filter { Calendar.current.isDate($0.startAt, inSameDayAs: selectedDay) }
    }

    public func daysWithSlots() -> Set<Date> {
        Set(slots.map { Calendar.current.startOfDay(for: $0.startAt) })
    }

    public func loadSlots() async {
        await fetchSlots()
    }

    private func reloadSlots() {
        let start = Calendar.current.startOfDay(for: selectedDay)
        if !window.contains(selectedDay) {
            window = DateInterval(start: start, duration: 7 * 86_400)
        }
        selectedSlot = nil
        slotTask?.cancel()
        slotTask = Task { await fetchSlots() }
    }

    private func fetchSlots() async {
        isLoadingSlots = true
        defer { isLoadingSlots = false }
        do {
            let data = try await host.client.run(BookingActivitySlotsQuery(variables: .init(
                activity: EntityRef(id: activity.id),
                from: DateTime(window.start),
                to: DateTime(window.end),
                services: serviceIds?.map { EntityRef(id: $0) }
            )))
            let now = Date()
            slots = data.bookingActivitySlots
                .filter { $0.startAt.date > now }
                .map {
                    BookingSlot(
                        startAt: $0.startAt.date,
                        endAt: $0.endAt.date,
                        spotsRemaining: $0.spotsRemaining,
                        capacity: $0.capacity
                    )
                }
            nextAvailabilityAfterWindow = data.next?.date
            error = nil
        } catch {
            if error.isCancellation { return }
            self.error = error.userFacingMessage
        }
    }

    /// The first opening in `slots` on a day after `day`, else `afterWindow`.
    /// Android's `AppointmentSlots.nextOpening` (android-buyer) is the same rule.
    nonisolated static func nextOpening(
        after day: Date,
        slots: [BookingSlot],
        afterWindow: Date?,
        calendar: Calendar = .current
    ) -> Date? {
        let start = calendar.startOfDay(for: day)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: start) else { return afterWindow }
        // Never `>=` between Dates: it crashes on iOS 27.2.
        return slots.map(\.startAt).filter { !($0 < nextDay) }.min() ?? afterWindow
    }

    /// Jumps to the next day with an opening: later in the loaded week, or past it.
    public func showNextAvailability() {
        guard let nextAvailability else { return }
        selectedDay = Calendar.current.startOfDay(for: nextAvailability)
    }

    // MARK: Checkout

    public var tipAmount: Int? {
        guard activity.acceptsTips, creditId == nil, tipPercent > 0 else { return nil }
        return basePrice * tipPercent / 100
    }

    public var canSubmit: Bool {
        phase == .choosing && selectedSlot != nil && form.isComplete
            && (activity.pricingMode == .duration || primaryServiceId != nil)
            && (!checksOutAsGuest || guest?.isComplete == true)
    }

    private func checkoutInput(taxCalculationId: String?, preview: Bool = false) -> CheckoutInput? {
        guard let slot = selectedSlot else { return nil }
        return CheckoutInput(
            items: [CheckoutItemInput(appointment: AppointmentItemInput(
                activity: activity.id,
                startAt: DateTime(slot.startAt),
                services: serviceIds,
                staffMember: activity.bookedWith?.id,
                useEntitlement: creditOptions.contains(where: { $0.id == creditId }) ? creditId : nil
            ))],
            formData: form.formData,
            giftCardCode: checkoutGiftCardCode,
            tipAmount: tipAmount,
            taxCalculationId: taxCalculationId,
            buyer: checksOutAsGuest ? (preview ? guest?.previewInput : guest?.input) : nil,
            attribution: preview ? nil : AttributionStore.shared.input()
        )
    }

    /// Re-prices the booking once the selection settles.
    public func schedulePreview() {
        previewTask?.cancel()
        guard let input = checkoutInput(taxCalculationId: nil, preview: true), creditId == nil else {
            preview = nil
            return
        }
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if let data = try? await host.client.run(PreviewAppointmentCheckoutQuery(variables: input)),
               data.previewCheckout.errors.isEmpty {
                preview = data.previewCheckout
            }
        }
    }

    public func submit() async {
        guard canSubmit, let input = checkoutInput(taxCalculationId: preview?.taxCalculationId) else { return }
        phase = .submitting
        error = nil
        let outcome = await CheckoutRunner.run(
            host: host,
            publishableKey: activity.stripePublishableKey,
            paidPurchase: paidPurchase,
            testCard: testCard,
            mint: AppointmentCheckoutMutation(variables: input),
            mintPayload: \.checkout,
            complete: { CompleteAppointmentPurchaseMutation(variables: .init(purchase: $0)) },
            completePayload: \.completePurchase
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            // `SetMyEmailMarketingConsent` is a `Me` write — a guest has none.
            if !checksOutAsGuest, form.hasEmailMarketingBlock, form.emailMarketingConsent {
                _ = try? await host.client.run(SetMyEmailMarketingConsentMutation(variables: .init(
                    business: EntityRef(id: activity.businessId)
                )))
            }
            guestAccountOffer = checksOutAsGuest
                ? GuestAccountOffer.make(
                    host: host,
                    buyer: guest?.input,
                    businessName: activity.businessName,
                    businessIconURL: activity.businessIconURL,
                    businessIconThumbHash: activity.businessIconThumbHash,
                    context: .booking
                )
                : nil
            phase = .booked(requested: activity.requiresApproval)
        case .canceled:
            phase = .choosing
        case .paidButIncomplete(let purchase, let message):
            paidPurchase = purchase
            error = message
            phase = .choosing
        case .failed(let message):
            error = message
            phase = .choosing
        }
        // The challenge token is single use: once a checkout minted with it
        // didn't complete, the next attempt needs a fresh one.
        if phase == .choosing, checksOutAsGuest { guest?.resetChallenge() }
    }
}

extension BookableActivity {
    /// The slot increments a booking occupies, counted the way the server's
    /// `resolveAppointmentRange` counts them: the chosen services' length
    /// rounded up to whole increments, or — with no services, and no end sent,
    /// which the apps never send — the shortest allowed run.
    public func increments(serviceMinutes: Int) -> Int {
        let step = max(1, incrementMinutes)
        guard serviceMinutes > 0 else { return max(1, minIncrements) }
        return max(1, (serviceMinutes + step - 1) / step)
    }
}
