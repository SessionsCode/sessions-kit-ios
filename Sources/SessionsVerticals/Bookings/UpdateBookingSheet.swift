import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// Update booking: the party's places, each with Remove, and Book to add more —
/// at the session's ticket types when it sells them, and at a seated show by
/// picking the new seats on its map. Places can go and come in the same
/// change: what it returns and what it costs are each quoted as they are
/// staged, a paid addition goes through the payment sheet first, and the
/// places marked to go are given back once the new ones have joined. The
/// web's `UpdateBookingSheet` for a buyer.
@MainActor
@Observable
final class UpdateBookingDraft {
    var removing: Set<ID> = []
    /// Places to add, per ticket type; `plainAdd` when the session sells none.
    var adding: [ID: Int] = [:]
    var plainAdd = 0
    /// The ticket type each picked seat is sold at, by bare seat id. A seat
    /// with none is sold at the first type the business lists.
    private(set) var seatTypes: [String: ID] = [:]
    private(set) var release: SeatReleasePreview?
    private(set) var addition: SeatAdditionPreview?
    /// The refund for the marked places, or the cost of the new ones,
    /// didn't come; each half says so, and offers it again, on its own.
    private(set) var releaseFailed = false
    private(set) var additionFailed = false
    private(set) var submitting = false
    var error: String?
    /// The test card Update pays with, at a business in test mode.
    var testCard: TestCard = .success
    /// Paid for, not yet added: finishing must only complete this purchase.
    private(set) var paidPurchase: ID?
    var ageRuleAccepted = false {
        didSet { if ageRuleAccepted { ageRuleInvalid = false } }
    }
    private(set) var ageRuleInvalid = false
    /// Counts refused presses, so each one brings the row back into view.
    private(set) var ageRuleNudge = 0

    /// The door age rule a booked party re-confirms for everyone in it before
    /// it grows. A queued party is asked when its offer is accepted.
    var ageRuleMinimum: Int? {
        guard manager.booking?.status == "confirmed" else { return nil }
        return session.detail?.admissionAge.minimumAge
    }

    let session: SessionBookingModel
    /// The booking keeps its draft (`updateDraft`) across a dismissal, so the
    /// draft doesn't keep the booking.
    private unowned let manager: BookingManagementModel
    @ObservationIgnored private var releaseTask: Task<Void, Never>?
    @ObservationIgnored private var additionTask: Task<Void, Never>?
    private(set) var quotingRelease = false
    private(set) var quotingAddition = false
    /// The session hasn't been read fresh for this draft yet: it opened on
    /// the client's kept answers (see `SessionBookingModel.init`).
    @ObservationIgnored var needsLoad = true

    init(manager: BookingManagementModel, sessionId: ID) {
        self.manager = manager
        session = SessionBookingModel(host: manager.host, sessionId: sessionId)
        // At a seated show the new places are seats, picked several at once.
        session.picksMany = true
    }

    /// The types a new place is sold at, a ticket at a time. A group rate is
    /// added a whole set at a time, which this sheet doesn't do, so it leaves
    /// those out, as the web does.
    var ticketTypes: [TicketType] { session.detail?.placeTicketTypes ?? [] }

    /// A seated show sells its new places as seats, each at a ticket type, so
    /// they are picked on the map rather than counted.
    var picksSeats: Bool {
        guard let detail = session.detail else { return false }
        return detail.sections.contains(where: \.assigned) && !ticketTypes.isEmpty
    }

    /// The added places cost money the card pays now — what the Payment
    /// section is shown for.
    var chargesCard: Bool {
        guard addedCount > 0, paidPurchase == nil, let addition else { return false }
        return addition.charged && addition.amount > 0
    }

    var isTestMode: Bool { TestCard.isTestMode(publishableKey: session.detail?.stripePublishableKey) }

    var addedCount: Int {
        if picksSeats { return session.pickedSeats.count }
        return ticketTypes.isEmpty ? plainAdd : adding.values.reduce(0, +)
    }

    /// Of the credits the marked places return, how many the places added in
    /// the same change spend (`creditsFromReleasing`): the save gives the
    /// marks back first and adds the new places on that credit, so those
    /// never reach the pass.
    var creditsCovering: Int {
        Self.creditsSplit(restored: release?.restoredCredits ?? 0, fromReleasing: addition?.creditsFromReleasing ?? 0, combined: addedCount > 0 && !removing.isEmpty).covering
    }

    /// The credits giving the marks back really puts back on the pass.
    var creditsBack: Int {
        Self.creditsSplit(restored: release?.restoredCredits ?? 0, fromReleasing: addition?.creditsFromReleasing ?? 0, combined: addedCount > 0 && !removing.isEmpty).back
    }

    /// What the marks return, split into what pays for the new places and
    /// what goes back on the pass. Only a change that adds and gives back at
    /// once spends any of it.
    nonisolated static func creditsSplit(restored: Int, fromReleasing: Int, combined: Bool) -> (back: Int, covering: Int) {
        let covering = combined ? min(max(0, fromReleasing), max(0, restored)) : 0
        return (max(0, restored - covering), covering)
    }

    /// Room left on the session for more places, when it is capped.
    var roomLeft: Int? {
        if let left = addition?.placesLeft { return left }
        return session.detail?.remainingCapacity
    }

    /// Whether the party can grow here. See `allowsAdding`.
    var canAdd: Bool {
        guard let detail = session.detail else { return false }
        return Self.allowsAdding(
            participantsMode: detail.participantsMode,
            seatedWithoutTypes: detail.sections.contains(where: \.assigned) && ticketTypes.isEmpty,
            roomLeft: roomLeft,
            addedCount: addedCount
        )
    }

    /// Whether the session takes one more guest at all, before anything is
    /// staged. What routes Invite a guest here rather than to a booking of
    /// the guest's own. See `takesGuest(participantsMode:…)`.
    var takesGuest: Bool {
        guard let detail = session.detail else { return false }
        return Self.takesGuest(
            participantsMode: detail.participantsMode,
            seatedWithoutTypes: detail.sections.contains(where: \.assigned) && ticketTypes.isEmpty,
            roomLeft: detail.remainingCapacity
        )
    }

    /// `allowsAdding` over the session alone: not a class each buyer books
    /// only for themselves, not a seated show without ticket types, and with
    /// room left.
    nonisolated static func takesGuest(
        participantsMode: ParticipantsMode,
        seatedWithoutTypes: Bool,
        roomLeft: Int?
    ) -> Bool {
        allowsAdding(
            participantsMode: participantsMode,
            seatedWithoutTypes: seatedWithoutTypes,
            roomLeft: roomLeft,
            addedCount: 0
        )
    }

    /// A class each buyer books only for themselves (`selfOnly`) has no guest
    /// to bring, as at the booking step, and the server refuses one. A seated
    /// show with no ticket types has nothing to sell a new seat at, so there
    /// the sheet only gives places back. Only while the session has room —
    /// the web's `canAddPlaces`. Places marked to go never stop new ones
    /// being added beside them: one change does both.
    nonisolated static func allowsAdding(
        participantsMode: ParticipantsMode,
        seatedWithoutTypes: Bool,
        roomLeft: Int?,
        addedCount: Int
    ) -> Bool {
        guard participantsMode != .selfOnly, !seatedWithoutTypes else { return false }
        return roomLeft.map { $0 > addedCount } ?? true
    }

    /// The most seats the map may hold for this addition: the web's ten, or
    /// the room left when that is less. Set as a pick starts from nothing —
    /// the seats it then holds take up room themselves.
    func prepareSeatPick() {
        guard session.pickedSeats.isEmpty else { return }
        session.seatCap = max(0, min(10, roomLeft ?? 10))
    }

    func type(of seat: Seat) -> TicketType? {
        let id = seatTypes[seat.bareId]
        return ticketTypes.first { $0.id == id } ?? ticketTypes.first
    }

    /// How many of the picked seats sell at `type`.
    func seatCount(_ type: TicketType) -> Int {
        session.pickedSeats.filter { self.type(of: $0)?.id == type.id }.count
    }

    /// Whether a ticket type's + has a seat to pick for it.
    var canAddSeatTicket: Bool {
        canAdd && paidPurchase == nil && session.canPickSeatBeside
    }

    /// A ticket type's +, as on a new booking: the best free seat beside the
    /// party, held, sold at `type`.
    func addSeatTicket(_ type: TicketType) async {
        prepareSeatPick()
        guard canAddSeatTicket, let seat = await session.pickSeatBeside() else { return }
        seatTypes[seat.bareId] = type.id
        requoteAddition()
    }

    /// A ticket type's −: one fewer `type` ticket, and the seat at the
    /// party's edge let go. When that seat sold at another type, a `type`
    /// seat takes the type it had, so only `type`'s count goes down.
    func removeSeatTicket(_ type: TicketType) async {
        guard paidPurchase == nil, !session.isHolding, seatCount(type) > 0,
              let edge = session.seatAtEdge else { return }
        let edgeType = self.type(of: edge)
        await session.releasePickedSeat(edge)
        // Only once the seat has gone: a release that didn't happen changes nothing.
        guard !session.pickedSeats.contains(where: { $0.bareId == edge.bareId }) else { return }
        if edgeType?.id != type.id,
           let other = session.pickedSeats.last(where: { self.type(of: $0)?.id == type.id }) {
            seatTypes[other.bareId] = edgeType?.id
            requoteAddition()
        }
    }

    /// The map's picks changed: a seat came or went.
    func seatsChanged() {
        let picked = Set(session.pickedSeats.map(\.bareId))
        seatTypes = seatTypes.filter { picked.contains($0.key) }
        requoteAddition()
    }

    func ceiling(_ type: TicketType) -> Int {
        var limit = (adding[type.id] ?? 0) + max(0, (roomLeft ?? .max) - addedCount)
        if let cap = type.maxPerOrder { limit = min(limit, cap) }
        if let available = type.available { limit = min(limit, available) }
        return limit
    }

    func setAdding(_ count: Int, for type: TicketType?) {
        if let type {
            adding[type.id] = count == 0 ? nil : min(count, ceiling(type))
        } else {
            plainAdd = max(0, min(count, plainAdd + max(0, (roomLeft ?? .max) - addedCount)))
        }
        requoteAddition()
    }

    /// Opened from Invite a guest (or Get more tickets): one new place, at
    /// the first ticket type the business lists, so its price and Pay are
    /// already there. See `stagesGuestOnOpen`.
    func stageGuestOnOpen() {
        guard Self.stagesGuestOnOpen(
            canAdd: canAdd,
            addedCount: addedCount,
            removing: !removing.isEmpty,
            picksSeats: picksSeats,
            paidPending: paidPurchase != nil
        ) else { return }
        setAdding(1, for: ticketTypes.first)
    }

    /// Never over a change already staged — a dismissed sheet keeps its rows,
    /// so a second Invite a guest doesn't stack another place — and never
    /// where a seat has to be picked first: a seated show opens to its map.
    /// The web's `addOnOpen`.
    nonisolated static func stagesGuestOnOpen(
        canAdd: Bool,
        addedCount: Int,
        removing: Bool,
        picksSeats: Bool,
        paidPending: Bool
    ) -> Bool {
        canAdd && addedCount == 0 && !removing && !picksSeats && !paidPending
    }

    func toggleRemoving(_ ticket: ManagedTicket) {
        // Paid-for seats wait to be added; nothing else changes meanwhile.
        guard paidPurchase == nil else { return }
        let marking = !removing.contains(ticket.id)
        for id in setMates(of: ticket, marking: marking) {
            if marking { removing.insert(id) } else { removing.remove(id) }
        }
        requoteRelease()
        // The new places are quoted with the marks gone: what they give back
        // can be the credit that pays for them.
        if addedCount > 0 { requoteAddition() }
    }

    /// How many tickets one press marks or unmarks at a price sold in sets:
    /// what's left of a broken set first, then whole sets.
    nonisolated static func marksAtOnce(held: Int, step: Int, marked: Int, marking: Bool) -> Int {
        let broken = held % step
        return broken > 0 && marked == (marking ? 0 : broken) ? broken : step
    }

    /// `ticket`, and on a group rate the rest of a set with it: a buyer gives
    /// a set back whole, so marking one marks that many of the same price —
    /// the others from the end of the list, never the booker's own or one
    /// already through the door — and undoing one undoes as many. A ticket
    /// handed to a friend breaks a set, so seven left of two sets of four mark
    /// the three left of the broken one first, then whole sets. The web's
    /// `toggleSeat`.
    private func setMates(of ticket: ManagedTicket, marking: Bool) -> [ID] {
        guard ticket.quantityStep > 1, let priceId = ticket.priceId, let booking = manager.booking else {
            return [ticket.id]
        }
        let others = booking.tickets.filter {
            $0.id != ticket.id && $0.priceId == priceId && !$0.checkedIn
                && !($0.participantId != nil && $0.participantId == booking.bookerParticipantId)
                && removing.contains($0.id) != marking
        }
        let held = booking.tickets.filter { $0.priceId == priceId }
        let count = Self.marksAtOnce(
            held: held.count,
            step: ticket.quantityStep,
            marked: held.filter { removing.contains($0.id) }.count,
            marking: marking
        )
        return [ticket.id] + others.reversed().prefix(count - 1).map(\.id)
    }

    private var priceInputs: [PriceQuantityInput]? {
        guard !ticketTypes.isEmpty else { return nil }
        if picksSeats {
            // One line per ticket type, in the business's order, each naming
            // the seats it sells.
            let picked = session.pickedSeats
            let lines = ticketTypes.compactMap { type -> PriceQuantityInput? in
                let seats = picked.filter { self.type(of: $0)?.id == type.id }
                return seats.isEmpty ? nil : PriceQuantityInput(price: type.id, quantity: seats.count, spots: seats.map(\.id))
            }
            return lines.isEmpty ? nil : lines
        }
        let picked = adding.compactMap { $0.value > 0 ? PriceQuantityInput(price: $0.key, quantity: $0.value) : nil }
        return picked.isEmpty ? nil : picked
    }

    /// Either half of the change is still being priced.
    var quoting: Bool { quotingRelease || quotingAddition }

    /// Every half that is staged has its quote, so saving says what it
    /// does: never a Pay or a Remove whose money the buyer hasn't seen.
    /// Places already paid for need no quote to be added.
    var isQuoted: Bool {
        (removing.isEmpty || release != nil) && (addedCount == 0 || paidPurchase != nil || addition != nil)
    }

    /// Both halves of the change quoted again: what comes back, what it costs.
    func requote() {
        requoteRelease()
        requoteAddition()
    }

    /// What giving the marked places back returns, quoted on its own so a
    /// seat picked meanwhile never asks for it again.
    func requoteRelease() {
        releaseTask?.cancel()
        release = nil
        releaseFailed = false
        guard !removing.isEmpty else {
            quotingRelease = false
            return
        }
        let booking = manager.bookingId, client = manager.host.client
        let seats = Array(removing)
        quotingRelease = true
        releaseTask = Task {
            defer { if !Task.isCancelled { quotingRelease = false } }
            let result = try? await client.run(PublicSeatReleasePreviewQuery(variables: .init(booking: booking, seats: seats)))
            guard !Task.isCancelled else { return }
            release = result?.me?.booking?.seatReleasePreview
            releaseFailed = release == nil
        }
    }

    /// What the new places cost.
    func requoteAddition() {
        additionTask?.cancel()
        addition = nil
        additionFailed = false
        guard addedCount > 0 else {
            quotingAddition = false
            return
        }
        let booking = manager.bookingId, client = manager.host.client
        let count = addedCount, prices = priceInputs, releasing = releasingWith
        quotingAddition = true
        additionTask = Task {
            // Quoted as the steppers settle, not on every tap.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            defer { if !Task.isCancelled { quotingAddition = false } }
            let result = try? await client.run(PublicSeatAdditionPreviewQuery(variables: .init(
                booking: booking,
                seats: count,
                prices: prices,
                releasing: releasing
            )))
            guard !Task.isCancelled else { return }
            addition = result?.me?.booking?.seatAdditionPreview
            additionFailed = addition == nil
        }
    }

    /// The marked places, as the addition is quoted and saved with them: in
    /// one change, the new places are priced with these gone, since what they
    /// give back can be the credit that pays for them (`addBookingSeats`).
    private var releasingWith: [ID]? {
        removing.isEmpty || paidPurchase != nil ? nil : Array(removing)
    }

    /// Adds the staged places (paying first when they cost something), then
    /// gives back the marked ones — in that order, so a payment that is
    /// stopped or refused leaves the party as it was. When the marks' credit
    /// is what pays for the new places, the server gives them back first
    /// instead, with nothing to charge. Returns whether the sheet can close.
    func submit() async -> Bool {
        submitting = true
        error = nil
        defer { submitting = false }
        let added = addedCount
        let removed = removing.count
        // A booked party is sent its confirmation again with the new places
        // on it; a queued one hears when it is let in.
        let emailed = manager.booking?.status == "confirmed"
        // Places already paid for were confirmed before they were paid for.
        if added > 0, ageRuleMinimum != nil, paidPurchase == nil, !ageRuleAccepted {
            ageRuleInvalid = true
            ageRuleNudge += 1
            return false
        }
        var toasts: [String] = []
        var released = 0
        if added > 0 {
            let joined = await add(count: added)
            released = releasedFirst
            releasedFirst = 0
            guard joined else {
                // Given back first, then refused: the marks have gone all the same.
                if released > 0 {
                    removing = []
                    let message = error
                    await manager.changed(String(format: L10n.string("manage.update.toast %@"), PeopleCount.string(released)))
                    manager.updateDraft = self
                    error = message
                    requote()
                }
                return false
            }
            // Said once it is paid, as the booked screen says it of a new booking.
            toasts.append(String(
                format: emailed ? L10n.string("manage.update.toastAddedEmailed %@") : L10n.string("manage.update.toastAdded %@"),
                PeopleCount.string(added)
            ))
        }
        if released > 0 {
            // Gone already, and their credit spent on the new places: unmark
            // them with the places `add` just cleared, or the closing sheet
            // reads "−1 person · 1 credit back" for a credit that never came.
            removing = []
            toasts.append(String(format: L10n.string("manage.update.toast %@"), PeopleCount.string(released)))
        } else if removed > 0 {
            do {
                let result = try await manager.host.client.run(PublicCancelBookingSeatsMutation(variables: .init(
                    booking: manager.bookingId,
                    seats: Array(removing)
                ))).cancelBookingSeats
                if let message = result.errors.combinedMessage {
                    return await keepRemoving(after: toasts, error: message)
                }
            } catch {
                return await keepRemoving(after: toasts, error: error.userFacingMessage)
            }
            toasts.append(String(format: L10n.string("manage.update.toast %@"), PeopleCount.string(removed)))
        }
        guard !toasts.isEmpty else { return true }
        await manager.changed(toasts.joined(separator: " "))
        return true
    }

    /// The new places joined but the marked ones didn't go: say what was
    /// added, keep the marks staged on the booking as it now is, and say why.
    private func keepRemoving(after toasts: [String], error message: String) async -> Bool {
        if !toasts.isEmpty {
            await manager.changed(toasts.joined(separator: " "))
            // `changed` lets the draft go; this one still holds the marks.
            manager.updateDraft = self
            requoteRelease()
        }
        error = message
        return false
    }

    /// How many marked places the last `add` gave back first. See `released`.
    @ObservationIgnored private var releasedFirst = 0

    /// Mints and pays for the staged places. Returns whether they joined.
    private func add(count: Int) async -> Bool {
        releasedFirst = 0
        let outcome = await CheckoutRunner.run(
            host: manager.host,
            publishableKey: session.detail?.stripePublishableKey,
            paidPurchase: paidPurchase,
            testCard: testCard,
            mint: PublicAddBookingSeatsMutation(variables: .init(
                booking: manager.bookingId,
                seats: count,
                prices: priceInputs,
                // The seats were held under this key; the server sells them
                // only to it.
                spotHolderKey: picksSeats ? session.holderKey : nil,
                ageRuleAccepted: ageRuleMinimum == nil ? nil : true,
                releasing: releasingWith
            )),
            mintPayload: { data in
                releasedFirst = data.addBookingSeats.released ?? 0
                return data.addBookingSeats
            },
            complete: { PublicCompleteSeatAdditionMutation(variables: .init(purchase: $0)) },
            completePayload: { $0.completePurchase }
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            // Sold to the booking: closing the sheet has nothing to let go.
            session.forgetPickedSeats()
            seatTypes = [:]
            adding = [:]
            plainAdd = 0
            additionTask?.cancel()
            addition = nil
            quotingAddition = false
            return true
        case .canceled:
            return false
        case .failed(let message):
            error = message
            return false
        case .paidButIncomplete(let purchase, let message):
            paidPurchase = purchase
            error = message
            return false
        }
    }
}

struct UpdateBookingSheet: View {
    let model: BookingManagementModel

    @Environment(\.dismiss) private var dismiss
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var draft: UpdateBookingDraft?
    /// The itemized charge or refund, which the bar grows into.
    @State private var showsSummary = false
    private static let ageRuleRow = "ageRuleRow"

    init(model: BookingManagementModel) {
        self.model = model
        // The draft Update was opened with (`openUpdate`), so the first frame
        // already draws the session and its room as the client last read
        // them — the booked page's own reads — never a generic skeleton.
        _draft = State(initialValue: model.updateDraft.flatMap {
            $0.session.sessionId == model.booking?.sessionId ? $0 : nil
        })
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            if let booking = model.booking, let draft {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    // The same step as a new booking: what it is for, the
                    // room's map, who's coming, then what it comes to.
                    if let detail = draft.session.detail {
                        BookingSummaryCard(detail: detail, posterURL: absolutePoster(detail))
                    } else {
                        bookingCard(booking)
                    }
                    if draft.picksSeats, let detail = draft.session.detail, draft.canAdd || !draft.session.pickedSeats.isEmpty {
                        // Picks apply as they're made: each tap holds one more
                        // seat for a new place, or lets a picked one go.
                        SeatPicker(model: draft.session, detail: detail)
                            .disabled(draft.paidPurchase != nil)
                    } else if draft.session.detail == nil, model.onSpotMap {
                        // Nothing kept of the session yet: the map's own
                        // loading footprint, where it will draw.
                        seatMapPlaceholder
                    }
                    // The new tickets, under the map as on a new booking: a
                    // stepper per type, no heading. At a seated show each +
                    // picks a seat beside the party and each − lets one go.
                    if !draft.ticketTypes.isEmpty, draft.session.detail != nil, draft.canAdd || draft.addedCount > 0 {
                        addTickets(draft)
                    }
                    party(booking, draft)
                    if draft.chargesCard {
                        CheckoutPaymentSection(
                            testMode: draft.isTestMode,
                            testCard: Binding(get: { draft.testCard }, set: { draft.testCard = $0 })
                        )
                        .disabled(draft.submitting)
                        .transition(.sessionsCollapse)
                    }
                    if let age = draft.ageRuleMinimum, draft.addedCount > 0, draft.paidPurchase == nil {
                        AdmissionAgeCheckbox(
                            prompt: L10n.Admission.prompt(age: age),
                            label: L10n.Admission.confirm(age: age, party: booking.tickets.count + draft.addedCount >= 2),
                            isOn: Binding(get: { draft.ageRuleAccepted }, set: { draft.ageRuleAccepted = $0 }),
                            invalid: draft.ageRuleInvalid
                        )
                        .id(Self.ageRuleRow)
                    }
                    if let error = draft.error {
                        SessionsInlineError(error)
                    }
                }
                .padding(SessionsSpacing.lg)
            } else {
                VStack(spacing: SessionsSpacing.md) {
                    SkeletonRow()
                    SkeletonRow()
                }
                .padding(SessionsSpacing.lg)
            }
        }
        .onChange(of: draft?.ageRuleNudge ?? 0) { _, _ in
            withAnimation { proxy.scrollTo(Self.ageRuleRow, anchor: .bottom) }
        }
        }
        .brandedSheetSurface(brand)
        .navigationTitle(L10n.string("manage.update.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            SessionsCloseToolbarItem()
        }
        // The booking step's bar: what the change is for and how many places
        // it moves, over the one action; a tap on the summary grows the bar
        // into the itemized charge or refund.
        .sessionsSummaryTray(
            isPresented: $showsSummary,
            isEnabled: itemizes,
            // The change being made, never behind Stripe's own sheet.
            isBusy: draft?.submitting == true && !host.isPresentingPayment,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            trayContent
        } bar: {
            // The booking step's bar, one layout for both: what the change
            // comes to over the full-width action. A tap on the summary
            // grows the bar into the itemized charge or refund.
            if let draft, let booking = model.booking {
                SessionsActionBar(showsHairline: !showsSummary && !draft.submitting) {
                    SessionsSummaryToggle(
                        barLabel(draft, booking),
                        // Beside Pay, which says the charge, no figure (what
                        // comes back, if anything, is the line itself);
                        // beside Add or Remove, what it comes to.
                        value: draft.chargesCard ? nil : barValue(draft, booking).nilIfEmptyFigure,
                        isPresented: $showsSummary,
                        isEnabled: itemizes,
                        accessibilityHint: L10n.string("booking.orderSummary.hint")
                    )
                } action: {
                    barAction
                }
            }
        }
        .onChange(of: draft?.session.pickedSeats.map(\.id) ?? []) { _, _ in
            draft?.seatsChanged()
        }
        // Closing without adding lets the seats picked here go back to the map
        // (never a hold made elsewhere, such as the booking screen's) —
        // unless they are paid for and still to be added, when they stay held
        // for the finish.
        .onDisappear {
            guard let draft, draft.paidPurchase == nil else { return }
            draft.session.releaseHolds()
        }
        .task {
            let addsGuest = model.addsGuestOnOpen
            model.addsGuestOnOpen = false
            // A dismissed sheet keeps its rows: reopened, it picks up the
            // change it was holding.
            if draft == nil { draft = model.preparedUpdateDraft() }
            // Drawn from the kept answers until now; read fresh once.
            if let draft, draft.needsLoad {
                draft.needsLoad = false
                await draft.session.load()
            }
            // The map's cap for this addition: the web's ten, or the room left.
            draft?.prepareSeatPick()
            if addsGuest { draft?.stageGuestOnOpen() }
        }
    }

    /// The session's card from the booking alone, before anything of the
    /// session is kept: its name, when, and the business's mark.
    private func bookingCard(_ booking: ManagedBooking) -> some View {
        BookingSummaryCard(
            title: booking.sessionName,
            when: booking.startAt.map {
                BookableSession.bookingSubheading(startAt: $0, endAt: booking.endAt, locationName: nil, timeZone: booking.timeZone)
            } ?? "",
            // Held for the venue and host line the session's own card
            // carries, so the card keeps its size when that lands.
            detail: " ",
            businessMark: BookingFace(id: "business", name: booking.businessName ?? "", url: booking.businessIconURL, thumbHash: booking.businessIconThumbHash)
        ) { EmptyView() }
    }

    /// The seat map's loading footprint, on its own ground — what
    /// `SeatPicker` draws while its seats are on the way.
    private var seatMapPlaceholder: some View {
        SkeletonView(cornerRadius: \.card)
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 160)
            .padding(SessionsSpacing.md)
            .spotMapGroundBand(brand)
            .accessibilityElement()
            .accessibilityLabel(L10n.string("common.loading"))
    }

    /// An activity's image URLs are host-relative; resolve them on the app's origin.
    private func absolutePoster(_ detail: BookableSession) -> URL? {
        detail.posterURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
    }

    /// Whether there is a change to itemize: places staged to add or to go.
    private var itemizes: Bool {
        guard let draft else { return false }
        return draft.addedCount > 0 || !draft.removing.isEmpty
    }

    /// The itemized charge or refund the bar raises: the web's payment
    /// summary block, every line led by its picture — the session's photo
    /// with the guests it adds, each place given back with its person, the
    /// card or pass the money goes to. What it comes to is the bar's.
    @ViewBuilder
    private var trayContent: some View {
        if let draft, let booking = model.booking {
            // What it all comes to is the bar's, right under the tray: never
            // said twice.
            money(booking, draft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SessionsSpacing.md)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        }
    }

    /// What leads the session's line, as the summary card leads: a show's
    /// poster, else the business's mark; a class's instructor; else a
    /// calendar tile.
    private func sessionArt(_ draft: UpdateBookingDraft) -> SessionsSummaryArt {
        let resolve = { (url: URL) in URL(string: url.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
        if let poster = draft.session.detail?.posterURL.flatMap(resolve) {
            return .photo(poster)
        }
        if let detail = draft.session.detail, detail.isPerformance {
            return .person(name: detail.businessName, url: detail.businessIconURL.flatMap(resolve))
        }
        if let instructor = draft.session.detail?.instructor {
            return .person(name: instructor.name, url: instructor.imageURL.flatMap(resolve))
        }
        return .photo(nil)
    }

    /// The guests being added on a line of the bill: the places sold at that
    /// line's ticket type, or every one when the bill has a single line.
    private func guests(on line: Int, of lines: [SeatAdditionPreview.Line], _ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> [SessionsSummaryPerson] {
        let rows = addedRows(draft, booking: booking)
        let picked = lines.count <= 1 || !lines.indices.contains(line)
            ? rows
            : rows.filter { $0.type?.name == lines[line].name }
        return picked.map { SessionsSummaryPerson(id: $0.id, name: guestName($0, of: rows, booking: booking)) }
    }

    /// A new place's name, numbered on from the places the booking already
    /// holds: a party of three adding two reads "Guest 4" and "Guest 5",
    /// never a second "Guest 2" beside the one it has. It is the number the
    /// place keeps once it is the booking's.
    private func guestName(_ row: AddedRow, of rows: [AddedRow], booking: ManagedBooking) -> String {
        Self.guestName(at: rows.firstIndex { $0.id == row.id } ?? 0, after: booking.tickets.count)
    }

    static func guestName(at index: Int, after held: Int) -> String {
        L10n.string("session.party.guest \(held + index + 1)")
    }

    /// Pay (or Add, or Remove): the tray stays up while it is made, its
    /// progress line running along its top, and goes if it is refused, so
    /// the reason under it shows.
    @ViewBuilder
    private var barAction: some View {
        if let draft {
            Button {
                Task {
                    if await draft.submit() {
                        // Saved: the next Update starts from the booking as it is.
                        model.updateDraft = nil
                        dismiss()
                    } else {
                        showsSummary = false
                    }
                }
            } label: {
                // "Pay | $31.64" while it charges the card, as every
                // checkout's Pay; else what saving does.
                if draft.chargesCard, let addition = draft.addition {
                    let verb = L10n.string("checkout.pay", table: .products)
                    let amount = Money.format(addition.amount, currencyCode: addition.currency)
                    SessionsAmountButtonLabel(verb: verb, amount: amount, spokenLabel: confirmLabel(draft))
                        .contentTransition(.opacity)
                } else {
                    Text(confirmLabel(draft))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
            // Red only when the change only takes places away.
            .buttonStyle(.sessions(!draft.removing.isEmpty && draft.addedCount == 0 ? .destructive : .primary, isLoading: draft.submitting))
            .disabled(draft.submitting || draft.quoting || !draft.isQuoted || (draft.removing.isEmpty && draft.addedCount == 0))
        }
    }

    /// Pay with the amount whenever the change charges the card, as every
    /// checkout's; else what saving does — Remove, Add, or, doing both for
    /// nothing, Update booking.
    private func confirmLabel(_ draft: UpdateBookingDraft) -> String {
        if draft.chargesCard, let addition = draft.addition {
            return String(format: L10n.string("checkout.payAmount %@"), Money.format(addition.amount, currencyCode: addition.currency))
        }
        let adds = draft.addedCount > 0, removes = !draft.removing.isEmpty
        if removes, !adds {
            return String(format: L10n.string("manage.update.confirm %@"), PeopleCount.string(draft.removing.count))
        }
        if adds, !removes {
            return String(format: L10n.string("manage.update.confirmAdd %@"), PeopleCount.string(draft.addedCount))
        }
        return L10n.string("manage.update.title")
    }

    /// Who's coming, as the booking step lists them: each place held now
    /// (× to mark it to go, ↺ to keep it), then each place being added
    /// ("Guest 3 · Adult · Adding", ×), then a quiet Bring a guest.
    @ViewBuilder
    private func party(_ booking: ManagedBooking, _ draft: UpdateBookingDraft) -> some View {
        let added = addedRows(draft, booking: booking)
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            VStack(spacing: 0) {
                ForEach(booking.tickets) { ticket in
                    seatRow(ticket, booking: booking, draft: draft)
                    if ticket.id != booking.tickets.last?.id || !added.isEmpty { Divider() }
                }
                ForEach(Array(added.enumerated()), id: \.element.id) { index, row in
                    addedRow(row, draft: draft, rows: added, booking: booking)
                        .transition(.sessionsCollapse)
                    if index < added.count - 1 { Divider() }
                }
            }
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.xs)
            .sessionsCardSurface(padding: 0)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(format: L10n.string(booking.status == "waitlisted" ? "manage.update.summaryQueued %@" : "manage.update.summary %@"), PeopleCount.string(booking.admissions)))
            // A plain place (no seats, no ticket types): Bring a guest, as on
            // a new booking. Seats come from the map; typed tickets from the
            // steppers under it.
            if !draft.picksSeats, draft.ticketTypes.isEmpty, draft.session.detail != nil, draft.canAdd {
                Button {
                    draft.setAdding(draft.plainAdd + 1, for: nil)
                } label: {
                    HStack(spacing: SessionsSpacing.sm) {
                        Image(systemName: "person.badge.plus")
                            .frame(width: 32)
                        Text(L10n.string("session.party.add"))
                            .font(SessionsTypography.rowTitle)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(brand.surfacePrimaryText)
                    .padding(.horizontal, SessionsSpacing.md)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(brand.radii.roundShape.strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1))
            }
            // "No room for more", or a small count of who else can join —
            // "118 more can join" on a big show is noise, so no line.
            if let left = draft.roomLeft, draft.addedCount > 0 || draft.canAdd,
               left - draft.addedCount <= 0 || RemainingCount.isShown(left - draft.addedCount) {
                Text(left - draft.addedCount <= 0
                    ? L10n.string("manage.update.addNoRoom")
                    : L10n.string("manage.update.roomLeft \(left - draft.addedCount)"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: SessionsSpacing.md) {
            // The booking's other changes, quiet, under who's coming.
            if model.canChangeSpot || model.canReschedule {
                HStack(spacing: SessionsSpacing.sm) {
                    if model.canChangeSpot {
                        Button { model.sheet = .changeSpot } label: {
                            Label(L10n.string("manage.update.changeSpot"), systemImage: "arrow.left.arrow.right")
                        }
                    }
                    if model.canReschedule {
                        Button { model.sheet = .reschedule } label: {
                            Label(L10n.string("manage.update.reschedule"), systemImage: "calendar")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(.bordered)
                .tint(brand.surfacePrimaryText)
                .font(SessionsTypography.rowSubtitle.weight(.medium))
                .disabled(!draft.removing.isEmpty || draft.addedCount > 0)
            }
        }
        .sessionsAnimation(value: added.map(\.id))
        .sessionsAnimation(value: draft.removing)
        .sensoryFeedback(.selection, trigger: draft.addedCount)
    }

    /// A place being added, for its row: a seat picked on the map, or a
    /// ticket (or plain place) from the steppers.
    private struct AddedRow: Identifiable {
        let id: String
        let number: Int
        let seat: Seat?
        let type: TicketType?
    }

    private func addedRows(_ draft: UpdateBookingDraft, booking: ManagedBooking) -> [AddedRow] {
        let start = booking.tickets.count - draft.removing.count + 1
        if draft.picksSeats {
            return draft.session.pickedSeats.enumerated().map { index, seat in
                AddedRow(id: "seat-\(seat.id.rawValue)", number: start + index, seat: seat, type: draft.type(of: seat))
            }
        }
        if draft.ticketTypes.isEmpty {
            return (0..<draft.plainAdd).map { AddedRow(id: "plain-\($0)", number: start + $0, seat: nil, type: nil) }
        }
        var rows: [AddedRow] = []
        for type in draft.ticketTypes {
            for n in 0..<(draft.adding[type.id] ?? 0) {
                rows.append(AddedRow(id: "\(type.id.rawValue)-\(n)", number: start + rows.count, seat: nil, type: type))
            }
        }
        return rows
    }

    private func addedRow(_ row: AddedRow, draft: UpdateBookingDraft, rows: [AddedRow], booking: ManagedBooking) -> some View {
        let name = guestName(row, of: rows, booking: booking)
        // What the place sells at; its seat is the pill, so it isn't said twice.
        let what = row.type?.name ?? row.seat.map { String(format: L10n.string("showtimes.seat %@"), $0.label) }
        return HStack(spacing: SessionsSpacing.md) {
            Avatar(name: name, size: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(SessionsTypography.rowTitle)
                Text([what, L10n.string(forKey: "manage.update.adding", table: .bookings)].compactMap { $0 }.joined(separator: " · "))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.positiveColor)
            }
            Spacer(minLength: SessionsSpacing.sm)
            // × takes the new place off, before its pill, so every row's
            // pill keeps one column at the trailing edge.
            rowButton(
                "xmark",
                label: row.seat.map { L10n.format("manage.update.removeAddedSeat %@ %@", table: .bookings, name, $0.label) }
                    ?? L10n.format("manage.update.removeNamed %@", table: .bookings, name)
            ) {
                if let seat = row.seat {
                    Task { await draft.session.releasePickedSeat(seat) }
                } else if let type = row.type {
                    draft.setAdding(max(0, (draft.adding[type.id] ?? 0) - 1), for: type)
                } else {
                    draft.setAdding(max(0, draft.plainAdd - 1), for: nil)
                }
            }
            .disabled(draft.session.isHolding || draft.paidPurchase != nil)
            spotPill(row.seat?.label, dimmed: false)
        }
        .padding(.vertical, SessionsSpacing.sm)
    }

    /// A row's small round control before its pill: × to take a place off,
    /// ↺ to keep one marked to go. Every row keeps its room, so the pills
    /// line up down the list.
    private func rowButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(width: 28, height: 28)
                .background(brand.surfacePrimaryText.opacity(0.06), in: Circle())
                // Drawn at 28pt, tapped at 44pt.
                .frame(width: Self.actionSlot, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The new tickets, as the booking step's ticket picker draws them: a
    /// stepper per type, no heading. At a seated show each type counts the
    /// seats sold at it, and its + picks one more seat beside the party.
    private func addTickets(_ draft: UpdateBookingDraft) -> some View {
        let currency = model.booking?.currency ?? "CAD"
        // Whether a seat is free beside the party, searched once for every row.
        let canAddSeat = draft.picksSeats && draft.canAddSeatTicket
        return VStack(spacing: 0) {
            ForEach(draft.ticketTypes) { type in
                let value = draft.picksSeats ? draft.seatCount(type) : draft.adding[type.id] ?? 0
                let canAdd = draft.picksSeats
                    ? canAddSeat
                    : draft.canAdd && value < draft.ceiling(type)
                HStack(spacing: SessionsSpacing.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.name).font(SessionsTypography.rowTitleStrong)
                        Text(Money.format(type.unitPrice, currencyCode: currency))
                            .font(SessionsTypography.rowSubtitle)
                    }
                    Spacer(minLength: 0)
                    TicketStepButton(symbol: "minus", enabled: value > 0 && !draft.session.isHolding) {
                        if draft.picksSeats {
                            Task { await draft.removeSeatTicket(type) }
                        } else {
                            draft.setAdding(value - 1, for: type)
                        }
                    }
                    .accessibilityLabel(String(format: L10n.string("showtimes.remove %@"), type.name))
                    Text("\(value)")
                        .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                        .frame(minWidth: 24)
                        .contentTransition(.numericText())
                        .accessibilityLabel(String(format: L10n.string("showtimes.quantity %@ %lld"), type.name, value))
                    TicketStepButton(symbol: "plus", enabled: canAdd && !draft.session.isHolding) {
                        if draft.picksSeats {
                            Task { await draft.addSeatTicket(type) }
                        } else {
                            draft.setAdding(value + 1, for: type)
                        }
                    }
                    .accessibilityLabel(String(format: L10n.string("showtimes.add %@"), type.name))
                }
                .padding(.vertical, SessionsSpacing.sm)
                if type.id != draft.ticketTypes.last?.id { Divider() }
            }
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .disabled(draft.paidPurchase != nil)
        .sessionsAnimation(value: draft.addedCount)
    }

    /// The bar's figure, never truncated: what adding comes to (the list
    /// price while the quote is on its way), what comes back, or nothing
    /// before anything is staged.
    private func barValue(_ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> String {
        // Both at once: what the card pays now leads; what comes back is the
        // tray's. Nothing to pay, what comes back is the figure.
        if draft.addedCount > 0, !draft.removing.isEmpty, let addition = draft.addition,
           !(addition.charged && addition.amount > 0), draft.release != nil {
            return refundValue(draft, booking)
        }
        if draft.addedCount > 0 {
            if let addition = draft.addition {
                return addition.charged && addition.amount > 0
                    ? Money.format(addition.amount, currencyCode: addition.currency)
                    : L10n.string("manage.update.noCharge")
            }
            let listed = draft.ticketTypes.reduce(0) { sum, type in
                sum + type.unitPrice * (draft.picksSeats ? draft.seatCount(type) : draft.adding[type.id] ?? 0)
            }
            return draft.ticketTypes.isEmpty ? "" : money(listed, booking)
        }
        if !draft.removing.isEmpty, draft.release != nil {
            return refundValue(draft, booking)
        }
        return ""
    }

    /// What giving places back returns: "$25.00 back", credits, or nothing.
    /// Credits the new places spend at once never reach the pass, so only
    /// what is left is "back"; when they spend it all, the pass covers them.
    private func refundValue(_ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> String {
        guard let release = draft.release else { return "" }
        if release.refundAmount > 0 {
            return L10n.format("manage.update.back %@", money(release.refundAmount, booking))
        }
        let back = draft.creditsBack
        if back > 0 {
            return L10n.format("manage.update.back %@", L10n.string("booking.creditCount \(back)"))
        }
        if draft.creditsCovering > 0 {
            return L10n.string("manage.update.covered")
        }
        return L10n.string("manage.update.noCharge")
    }

    /// The bar's line over its figure, as a new booking's bar names its
    /// basket: the tickets being added ("1× Adult, 1× Student & senior"),
    /// "+1 guest", "−2 people", or the party as it stands.
    private func barLabel(_ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> String {
        // Both at once, paying: the figure is the charge, so the line over
        // it says what comes back ("$25.00 back").
        if draft.chargesCard, !draft.removing.isEmpty, draft.release != nil {
            let back = refundValue(draft, booking)
            if back != L10n.string("manage.update.noCharge") { return back }
        }
        if draft.addedCount > 0, draft.removing.isEmpty, !draft.ticketTypes.isEmpty {
            let picked = draft.ticketTypes.compactMap { type -> (TicketType, Int)? in
                let count = draft.picksSeats ? draft.seatCount(type) : draft.adding[type.id] ?? 0
                return count > 0 ? (type, count) : nil
            }
            let named = picked.prefix(ticketBandSummaryLimit)
                .map { L10n.format("booking.ticketLine %lld %@", $0.1, $0.0.name) }
                .joined(separator: ", ")
            let rest = picked.count - ticketBandSummaryLimit
            if !named.isEmpty {
                return rest > 0 ? L10n.string("booking.ticketBandsMore \(named) \(rest)") : named
            }
        }
        if draft.addedCount > 0 || !draft.removing.isEmpty { return changeLabel(draft) }
        return PeopleCount.string(booking.tickets.count)
    }

    /// "+1 guest", "−2 people", both ("+1 guest, −2 people"), or the
    /// sheet's title.
    private func changeLabel(_ draft: UpdateBookingDraft) -> String {
        var parts: [String] = []
        if draft.addedCount > 0 { parts.append(L10n.string("manage.update.plusGuests \(draft.addedCount)")) }
        if !draft.removing.isEmpty { parts.append(removingLabel(draft)) }
        return parts.isEmpty ? L10n.string("manage.update.title") : L10n.names(parts, width: .narrow)
    }

    /// "−2 people".
    private func removingLabel(_ draft: UpdateBookingDraft) -> String {
        L10n.format("manage.update.minusPeople %@", PeopleCount.string(draft.removing.count))
    }

    private func seatRow(_ ticket: ManagedTicket, booking: ManagedBooking, draft: UpdateBookingDraft) -> some View {
        let isBooker = ticket.participantId != nil && ticket.participantId == booking.bookerParticipantId
        // A business can close giving places back (`buyerCancellation`):
        // only the whole booking, or nothing, which its staff then handle.
        let policyLock: String? = booking.status != "confirmed"
            ? nil
            : booking.buyerCancellation == "none"
                ? String(format: L10n.string("manage.update.lockedContact %@"), booking.businessName ?? "")
                : booking.buyerCancellation == "wholeBooking" && !isBooker ? L10n.string("manage.update.lockedWholeBooking") : nil
        let locked: String? = ticket.checkedIn
            ? L10n.string("tickets.checkedIn")
            : policyLock ?? (isBooker || booking.tickets.count - draft.removing.count <= 1 && !draft.removing.contains(ticket.id)
                ? L10n.string("manage.update.lockedBooker")
                : nil)
        let marked = draft.removing.contains(ticket.id)
        let name = ticket.participantName ?? String(format: L10n.string("manage.update.seatUnnamed %@ %lld"), ticket.typeName ?? L10n.string("manage.update.guest"), ticket.number)
        return HStack(spacing: SessionsSpacing.md) {
            // A face on every place: the person's photo, else their initials
            // or the place's number.
            Avatar(name: ticket.participantName ?? "\(ticket.number)", url: ticket.avatarURL, thumbHash: ticket.avatarThumbHash, size: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(SessionsTypography.rowTitle)
                    .strikethrough(marked)
                if marked {
                    Text(L10n.string("manage.update.removing"))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(brand.criticalColor)
                } else if let detail = locked ?? (ticket.participantName != nil ? ticket.typeName : nil) {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: SessionsSpacing.sm)
            // × marks the place to go, ↺ keeps it once marked — before the
            // pill, in a slot every row keeps, so the pills line up at the
            // trailing edge down the list.
            Group {
                if marked {
                    rowButton("arrow.uturn.backward", label: L10n.format("manage.update.keep %@", table: .bookings, name)) {
                        draft.toggleRemoving(ticket)
                    }
                } else if locked == nil {
                    rowButton("xmark", label: L10n.format("manage.update.removeNamed %@", table: .bookings, name)) {
                        draft.toggleRemoving(ticket)
                    }
                } else {
                    Color.clear.frame(width: Self.actionSlot, height: 1)
                }
            }
            // The place's spot, as the booking step's pill, in the column
            // every row keeps so the numbers line up down the list.
            spotPill(ticket.spotLabel ?? ticket.seatLabel, dimmed: marked)
        }
        .padding(.vertical, SessionsSpacing.sm)
    }

    /// The tray's lines: what giving places back returns, then what the new
    /// places cost — either, or both under a rule — each quoted on its own.
    private func money(_ booking: ManagedBooking, _ draft: UpdateBookingDraft) -> some View {
        let removes = !draft.removing.isEmpty, adds = draft.addedCount > 0
        return VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            if removes {
                if let release = draft.release {
                    // The rest of the party keeps its booking, said unless
                    // the new places' own note says what follows.
                    let additionNotes = adds && (booking.status == "waitlisted" || !(draft.addition.map { $0.charged && $0.amount > 0 } ?? false))
                    releaseLines(release, booking, draft, alone: !additionNotes)
                } else if draft.quotingRelease {
                    quoteSkeleton
                } else if draft.releaseFailed {
                    quoteFailed { draft.requoteRelease() }
                }
            }
            if removes, adds {
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
            }
            if adds {
                if let addition = draft.addition {
                    additionLines(addition, booking, draft)
                } else if draft.quotingAddition {
                    quoteSkeleton
                } else if draft.additionFailed {
                    quoteFailed { draft.requoteAddition() }
                }
            }
        }
    }

    /// A half whose quote didn't come, in its own place, with Try again.
    private func quoteFailed(retry: @escaping () -> Void) -> some View {
        HStack {
            Text(L10n.string("manage.update.previewFailed"))
                .font(SessionsTypography.caption)
                .foregroundStyle(brand.criticalColor)
            Button(L10n.string("manage.update.previewRetry"), action: retry)
                .font(SessionsTypography.caption.weight(.semibold))
        }
    }

    /// A quote's own lines, as skeletons, while it is priced: a line's
    /// picture and words, then a note.
    private var quoteSkeleton: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                SkeletonView(cornerRadius: \.md).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 4) {
                    SkeletonText(characters: 22)
                    SkeletonText(characters: 14, font: SessionsTypography.caption)
                }
            }
            SkeletonText(characters: 40, font: SessionsTypography.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("manage.update.previewLoading"))
    }

    /// Giving places back, in as few lines as it takes: one line for the
    /// places that go, with their faces, then one per place the money goes
    /// back to — every refund to the same card is one line, however many
    /// charges it comes from — and what the pass gets back.
    @ViewBuilder
    private func releaseLines(_ release: SeatReleasePreview, _ booking: ManagedBooking, _ draft: UpdateBookingDraft, alone: Bool) -> some View {
        // The places that go, a line per ticket type as checkout draws the
        // places bought — the type, led by the session's picture, with the
        // people under it — marked as going. The bar already counts them.
        ForEach(Self.goingByType(booking.tickets.filter { draft.removing.contains($0.id) }, guest: L10n.string("manage.update.guest")), id: \.name) { group in
            SessionsSummaryLine(
                group.name,
                value: nil,
                detail: L10n.string("manage.update.removing"),
                detailColor: brand.criticalColor,
                art: sessionArt(draft),
                people: group.tickets.map {
                    SessionsSummaryPerson(id: $0.id.rawValue, name: ticketName($0), url: $0.avatarURL, thumbHash: $0.avatarThumbHash)
                }
            )
        }
        // Where the money goes, under a rule, as checkout sets what pays
        // apart from what is bought (and as Android draws it).
        let refundShows = release.collectedAmount > 0 && (release.refundAmount > 0 || release.refundBreakdown.contains { $0.amount > 0 })
        let creditsBack = draft.creditsBack
        if !draft.removing.isEmpty, refundShows || creditsBack > 0 || release.balanceReleased > 0 {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
        if release.collectedAmount > 0 {
            let shares = RefundDestination.merging(release.refundBreakdown)
            if shares.isEmpty {
                if release.refundAmount > 0 {
                    SessionsSummaryLine(L10n.string("manage.update.moneyRefund"), value: money(release.refundAmount, booking), art: .card(brand: nil), tone: .credit)
                }
            } else {
                ForEach(shares) { share in
                    let amount = money(share.amount, booking)
                    SessionsSummaryLine(
                        refundLabel(share),
                        value: amount,
                        detail: refundDetail(share),
                        art: refundArt(share),
                        tone: .credit
                    )
                    // The card's brand is art on screen, so it is said aloud.
                    .accessibilityLabel("\(spokenRefundLabel(share)), \(amount)")
                }
            }
            if release.refundAmount == 0 {
                note(L10n.string("manage.update.moneyRefundNone"))
            } else if release.refundAmount < release.collectedAmount {
                note(String(format: L10n.string("manage.update.moneyRefundPolicy %@"), money(release.collectedAmount, booking)))
            }
        }
        if release.balanceReleased > 0 {
            moneyLine(L10n.string("manage.update.moneyReleased"), money(release.balanceReleased, booking))
        }
        if creditsBack > 0 {
            // What goes back on the pass, as the pass's own mini card.
            SessionsSummaryLine(
                L10n.string("booking.creditCount \(creditsBack)"),
                value: nil,
                detail: L10n.string("manage.update.credits \(creditsBack)"),
                art: .product(name: booking.businessName ?? "", url: booking.businessIconURL)
            )
        }
        // With places coming too, the addition's own note says what follows.
        if alone {
            note(L10n.string(booking.status == "waitlisted" ? "manage.update.keepsQueued" : "manage.update.keeps"))
        }
    }

    /// The places going, grouped by the ticket type each was sold at, in the
    /// order the party lists them; a place with no type goes under `guest`.
    nonisolated static func goingByType(_ tickets: [ManagedTicket], guest: String) -> [(name: String, tickets: [ManagedTicket])] {
        var groups: [(name: String, tickets: [ManagedTicket])] = []
        for ticket in tickets {
            let name = ticket.typeName ?? guest
            if let index = groups.firstIndex(where: { $0.name == name }) {
                groups[index].tickets.append(ticket)
            } else {
                groups.append((name, [ticket]))
            }
        }
        return groups
    }

    /// A held place's name: its person, else its type and number.
    private func ticketName(_ ticket: ManagedTicket) -> String {
        ticket.participantName ?? String(format: L10n.string("manage.update.seatUnnamed %@ %lld"), ticket.typeName ?? L10n.string("manage.update.guest"), ticket.number)
    }

    @ViewBuilder
    private func additionLines(_ addition: SeatAdditionPreview, _ booking: ManagedBooking, _ draft: UpdateBookingDraft) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            let format = { (cents: Int) in Money.format(cents, currencyCode: addition.currency) }
            let title = draft.session.detail?.title ?? L10n.string("manage.update.title")
            if addition.charged {
                if let bill = SeatAdditionBill(addition, labels: .localized, money: format, rate: { SeatAdditionBill.formatRate($0) }) {
                    // The order's own bill, as its payment sheet will read
                    // once they're on it: each type at its price, led by
                    // the session's photo with the guests it is for, then
                    // the booking fee, what came off, and each tax at its
                    // rate.
                    ForEach(Array(bill.items.enumerated()), id: \.element.id) { index, row in
                        SessionsSummaryLine(
                            row.label,
                            value: format(row.cents),
                            detail: row.detail,
                            art: sessionArt(draft),
                            people: guests(on: index, of: addition.lines, draft, booking)
                        )
                    }
                    if bill.showsSubtotal {
                        moneyLine(bill.subtotal.label, format(bill.subtotal.cents))
                    }
                    ForEach(bill.adjustments) { row in
                        moneyLine(row.label, format(row.cents), detail: row.detail, credit: row.cents < 0)
                    }
                    // The card that pays, under a rule; what it comes to
                    // is the bar's.
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    dueLine(bill.due.label, draft)
                } else {
                    ForEach(Array(addition.lines.enumerated()), id: \.offset) { index, line in
                        SessionsSummaryLine(
                            "\(line.quantity)× \(line.name)",
                            value: format(line.amount),
                            art: sessionArt(draft),
                            people: guests(on: index, of: addition.lines, draft, booking)
                        )
                    }
                    if addition.tax > 0 {
                        moneyLine(L10n.string("manage.update.moneyTax"), format(addition.tax))
                    }
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    dueLine(L10n.string("manage.update.moneyDueNow"), draft)
                }
            } else {
                // Nothing to pay: the session, with the guests it adds —
                // and, when the places going back pay for them, that they do.
                let covering = draft.creditsCovering
                SessionsSummaryLine(
                    title,
                    value: L10n.string("manage.update.noCharge"),
                    detail: covering > 0
                        ? L10n.string(covering == 1 ? "manage.update.coveredByReleasing.one" : "manage.update.coveredByReleasing.other")
                        : L10n.string("manage.update.plusGuests \(draft.addedCount)"),
                    art: sessionArt(draft),
                    people: guests(on: 0, of: [], draft, booking),
                    tone: .subdued
                )
            }
            // A charge's bill stands alone: that the confirmation is
            // emailed is said once it is paid, in the toast, as the
            // booked screen says it of a new booking.
            if booking.status == "waitlisted" {
                note(L10n.string("manage.update.addQueued"))
            } else if !(addition.charged && addition.amount > 0) {
                note(L10n.string("manage.update.addFree"))
            }
        }
    }

    /// What is due now, strong, led by the card that pays it: the test card's
    /// brand at a business in test mode, a plain card otherwise (the payment
    /// sheet picks the real one).
    private func dueLine(_ label: String, _ draft: UpdateBookingDraft) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            SessionsCardBrandTile(brand: draft.isTestMode ? draft.testCard.brand : nil)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(SessionsTypography.rowTitleStrong)
                if draft.isTestMode {
                    // The brand is the art beside it: under it, only its
                    // last four, as the refund line says where money goes.
                    Text(verbatim: "•••• \(draft.testCard.last4)")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        // The brand is art on screen, so it is said aloud.
        .accessibilityLabel(draft.isTestMode ? "\(label), \(PaymentCardLabel.spoken(brand: draft.testCard.brand, last4: draft.testCard.last4))" : label)
    }

    /// A refund's picture: the card it goes back to, the gift card, or the
    /// money the business hands back itself.
    private func refundArt(_ share: RefundDestination) -> SessionsSummaryArt {
        if share.card != nil { return .card(brand: share.card?.brand) }
        if share.source == "giftCard" { return .giftCard }
        if share.source == "external" { return .cash }
        return .card(brand: nil)
    }

    /// One line of the money block: an item (a type of place) at row size,
    /// the subtotal and what comes on or off it quieter, the total strong.
    private func moneyLine(_ label: String, _ value: String, detail: String? = nil, strong: Bool = false, credit: Bool = false, item: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                if let detail {
                    Text(detail)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer()
            Text(value)
                .monospacedDigit()
                .foregroundStyle(credit ? brand.positiveColor : Color.primary)
        }
        .font(strong ? SessionsTypography.rowTitleStrong : item ? SessionsTypography.rowTitle : SessionsTypography.rowSubtitle)
        .accessibilityElement(children: .combine)
    }

    /// An amount in the business's own currency.
    private func money(_ subunits: Int, _ booking: ManagedBooking) -> String {
        Money.format(subunits, currencyCode: booking.currency)
    }

    /// "Refund", with where it goes under it (`refundDetail`), so a line
    /// never runs out of room beside its amount; "Returned the way you
    /// paid" for money the business took outside Sessions and hands back
    /// itself.
    private func refundLabel(_ share: RefundDestination) -> String {
        share.source == "external" && share.card == nil
            ? L10n.string("manage.update.moneyRefundExternal")
            : L10n.string("manage.update.moneyRefund")
    }

    /// Where a refund goes, under "Refund": "•••• 4242" beside the card's own
    /// art (never the brand in words), the gift card ("•••• ABCD"), or nil.
    private func refundDetail(_ share: RefundDestination) -> String? {
        if let last4 = share.card?.last4 { return "•••• \(last4)" }
        if share.source == "giftCard" {
            if let last4 = GiftCardCodeLabel.last4(share.giftCardCode) { return "•••• \(last4)" }
            return L10n.string("manage.update.moneyRefundGiftCard")
        }
        return nil
    }

    /// The line as VoiceOver reads it: the whole destination, a card by its
    /// brand ("Refund to Visa ending in 4242"), since the art says it on screen.
    private func spokenRefundLabel(_ share: RefundDestination) -> String {
        if let card = share.card, let last4 = card.last4 {
            return String(format: L10n.string("manage.update.moneyRefundTo %@"), PaymentCardLabel.spoken(brand: card.brand, last4: last4))
        }
        if share.source == "giftCard" {
            if let last4 = GiftCardCodeLabel.last4(share.giftCardCode) {
                return String(format: L10n.string("manage.update.moneyRefundGiftCardCode %@"), last4)
            }
            return L10n.string("manage.update.moneyRefundGiftCard")
        }
        return refundLabel(share)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(SessionsTypography.caption)
            .foregroundStyle(Color.sessionsSubduedText)
    }

    /// The slot every party row keeps before its pill — ×, ↺, or nothing —
    /// so the spot pills after it line up down the list, as the web's
    /// `PartyList` grid keeps them.
    static let actionSlot: CGFloat = 44

    /// Whether the list has a spot column at all: any place on the map.
    private var picksSpots: Bool {
        model.booking?.tickets.contains { ($0.spotLabel ?? $0.seatLabel) != nil } ?? false
    }

    /// A place's spot as the booking step's pill, or the pill's room left
    /// empty: either way the column is there. A place being removed keeps
    /// its pill, faded.
    @ViewBuilder
    private func spotPill(_ spot: String?, dimmed: Bool) -> some View {
        if let spot {
            Text(spot)
                .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                .foregroundStyle(brand.accentOnColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 44, height: 28)
                .background(brand.accentColor, in: brand.radii.roundShape)
                .opacity(dimmed ? 0.4 : 1)
                .accessibilityLabel(String(format: L10n.string("showtimes.seat %@"), spot))
        } else if picksSpots {
            Color.clear.frame(width: 44, height: 28)
        }
    }
}

/// Where a refund goes back to, with every share bound there added up: a
/// party paid for in two charges on the same card is refunded in two, but
/// reads as one line, "Refund •••• 4242  $25.00".
struct RefundDestination: Identifiable, Hashable {
    let id: String
    let source: String
    let card: SeatReleasePreview.Refund.Card?
    let giftCardCode: String?
    var amount: Int

    /// The shares with money in them, one per destination
    /// (`refundDestinationKey`), in the order each first appears. A share
    /// that names no card or gift card keeps a line of its own.
    static func merging(_ shares: [SeatReleasePreview.Refund]) -> [RefundDestination] {
        var merged: [RefundDestination] = []
        for share in shares where share.amount > 0 {
            let key = refundDestinationKey(source: share.source, cardBrand: share.card?.brand, cardLast4: share.card?.last4, giftCardCode: share.giftCardCode)
            if let key, let index = merged.firstIndex(where: { $0.id == key }) {
                merged[index].amount += share.amount
            } else {
                merged.append(RefundDestination(id: key ?? "unnamed:\(merged.count)", source: share.source, card: share.card, giftCardCode: share.giftCardCode, amount: share.amount))
            }
        }
        return merged
    }
}

private extension String {
    /// Nil for an empty figure, so the bar keeps no blank amount.
    var nilIfEmptyFigure: String? { isEmpty ? nil : self }
}
