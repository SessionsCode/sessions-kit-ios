import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// Update booking: the party's places, each with Remove, and Book to add more —
/// at the session's ticket types when it sells them, and at a seated show by
/// picking the new seats on its map. What the change returns or
/// costs is quoted as it is staged, and a paid addition goes through the
/// payment sheet before the places join the booking. The web's
/// `UpdateBookingSheet` for a buyer.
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
    private(set) var quoting = false
    private(set) var quoteFailed = false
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
    @ObservationIgnored private var quoteTask: Task<Void, Never>?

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
            removing: !removing.isEmpty,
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
            removing: false,
            roomLeft: roomLeft,
            addedCount: 0
        )
    }

    /// A class each buyer books only for themselves (`selfOnly`) has no guest
    /// to bring, as at the booking step, and the server refuses one. A seated
    /// show with no ticket types has nothing to sell a new seat at, so there
    /// the sheet only gives places back. One kind of change at a time, and
    /// only while the session has room — the web's `canAddPlaces`.
    nonisolated static func allowsAdding(
        participantsMode: ParticipantsMode,
        seatedWithoutTypes: Bool,
        removing: Bool,
        roomLeft: Int?,
        addedCount: Int
    ) -> Bool {
        guard participantsMode != .selfOnly, !seatedWithoutTypes, !removing else { return false }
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
        requote()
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
            requote()
        }
    }

    /// The map's picks changed: a seat came or went.
    func seatsChanged() {
        let picked = Set(session.pickedSeats.map(\.bareId))
        seatTypes = seatTypes.filter { picked.contains($0.key) }
        if !picked.isEmpty { removing = [] }
        requote()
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
        removing = []
        requote()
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
        if marking {
            adding = [:]
            plainAdd = 0
            seatTypes = [:]
            session.releaseHolds()
        }
        requote()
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

    func requote() {
        quoteTask?.cancel()
        release = nil
        addition = nil
        quoteFailed = false
        let booking = manager.bookingId
        let client = manager.host.client
        if !removing.isEmpty {
            let seats = Array(removing)
            quoting = true
            quoteTask = Task {
                defer { if !Task.isCancelled { quoting = false } }
                let result = try? await client.run(PublicSeatReleasePreviewQuery(variables: .init(booking: booking, seats: seats)))
                guard !Task.isCancelled else { return }
                release = result?.me?.booking?.seatReleasePreview
                quoteFailed = release == nil
            }
        } else if addedCount > 0 {
            let count = addedCount, prices = priceInputs
            quoting = true
            quoteTask = Task {
                // Quoted as the steppers settle, not on every tap.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                defer { if !Task.isCancelled { quoting = false } }
                let result = try? await client.run(PublicSeatAdditionPreviewQuery(variables: .init(booking: booking, seats: count, prices: prices)))
                guard !Task.isCancelled else { return }
                addition = result?.me?.booking?.seatAdditionPreview
                quoteFailed = addition == nil
            }
        } else {
            quoting = false
        }
    }

    /// Gives back the marked places, or adds the staged ones (paying first when
    /// they cost something). Returns whether the sheet can close.
    func submit() async -> Bool {
        submitting = true
        error = nil
        defer { submitting = false }
        if !removing.isEmpty {
            let count = removing.count
            do {
                let result = try await manager.host.client.run(PublicCancelBookingSeatsMutation(variables: .init(
                    booking: manager.bookingId,
                    seats: Array(removing)
                ))).cancelBookingSeats
                if let message = result.errors.combinedMessage {
                    error = message
                    return false
                }
                await manager.changed(String(format: L10n.string("manage.update.toast %@"), PeopleCount.string(count)))
                return true
            } catch {
                self.error = error.userFacingMessage
                return false
            }
        }
        let count = addedCount
        guard count > 0 else { return true }
        // A booked party is sent its confirmation again with the new places on
        // it; a queued one hears when it is let in.
        let emailed = manager.booking?.status == "confirmed"
        // Places already paid for were confirmed before they were paid for.
        if ageRuleMinimum != nil, paidPurchase == nil, !ageRuleAccepted {
            ageRuleInvalid = true
            ageRuleNudge += 1
            return false
        }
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
                ageRuleAccepted: ageRuleMinimum == nil ? nil : true
            )),
            mintPayload: { $0.addBookingSeats },
            complete: { PublicCompleteSeatAdditionMutation(variables: .init(purchase: $0)) },
            completePayload: { $0.completePurchase }
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            // Sold to the booking: closing the sheet has nothing to let go.
            session.forgetPickedSeats()
            seatTypes = [:]
            // Said once it is paid, as the booked screen says it of a new booking.
            await manager.changed(String(
                format: emailed ? L10n.string("manage.update.toastAddedEmailed %@") : L10n.string("manage.update.toastAdded %@"),
                PeopleCount.string(count)
            ))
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
    /// The itemized charge or refund, risen from the bar.
    @State private var showsSummary = false
    private static let ageRuleRow = "ageRuleRow"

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
                        SkeletonView(cornerRadius: \.md).frame(height: 84)
                    }
                    if draft.picksSeats, let detail = draft.session.detail, draft.canAdd || !draft.session.pickedSeats.isEmpty {
                        // Picks apply as they're made: each tap holds one more
                        // seat for a new place, or lets a picked one go.
                        SeatPicker(model: draft.session, detail: detail)
                            .disabled(draft.paidPurchase != nil || !draft.removing.isEmpty)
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
        // it moves, beside the one action; a tap on the summary raises the
        // itemized charge or refund from the bar.
        .sessionsSummaryTray(
            isPresented: $showsSummary,
            isEnabled: itemizes,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            trayContent
        } bar: {
            // The booking step's bar, one layout for both: what the change
            // comes to over the full-width action. A tap on the summary
            // raises the itemized charge or refund from the bar.
            if let draft, let booking = model.booking {
                SessionsActionBar(showsHairline: !showsSummary) {
                    SessionsSummaryToggle(
                        barLabel(draft, booking),
                        value: barValue(draft, booking),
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
            if draft == nil {
                guard let sessionId = model.booking?.sessionId else { return }
                // A dismissed sheet keeps its rows: reopened, it picks up the
                // change it was holding.
                if let kept = model.updateDraft, kept.session.sessionId == sessionId {
                    draft = kept
                } else {
                    let fresh = UpdateBookingDraft(manager: model, sessionId: sessionId)
                    model.updateDraft = fresh
                    draft = fresh
                    await fresh.session.load()
                }
            }
            // The map's cap for this addition: the web's ten, or the room left.
            draft?.prepareSeatPick()
            if addsGuest { draft?.stageGuestOnOpen() }
        }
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
    /// card or pass the money goes to — then what it comes to, set apart by
    /// a rule.
    @ViewBuilder
    private var trayContent: some View {
        if let draft, let booking = model.booking {
            VStack(spacing: 0) {
                money(booking, draft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(SessionsSpacing.md)
                // A charge's bill ends on what is due, and a free addition's
                // line says "No charge" itself; a refund sums up under a rule.
                if draft.release != nil {
                    Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                    SessionsSummaryRow(changeLabel(draft), value: barValue(draft, booking), emphasis: .total)
                        .padding(SessionsSpacing.md)
                }
            }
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

    /// Pay (or Add, or Remove): it puts the tray away as it goes.
    @ViewBuilder
    private var barAction: some View {
        if let draft {
            Button {
                showsSummary = false
                Task {
                    if await draft.submit() {
                        // Saved: the next Update starts from the booking as it is.
                        model.updateDraft = nil
                        dismiss()
                    }
                }
            } label: {
                Text(confirmLabel(draft))
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .buttonStyle(.sessions(draft.removing.isEmpty ? .primary : .destructive, isLoading: draft.submitting))
            .disabled(draft.submitting || draft.quoting || (draft.removing.isEmpty && draft.addedCount == 0))
        }
    }

    private func confirmLabel(_ draft: UpdateBookingDraft) -> String {
        if !draft.removing.isEmpty {
            return String(format: L10n.string("manage.update.confirm %@"), PeopleCount.string(draft.removing.count))
        }
        let added = PeopleCount.string(draft.addedCount)
        if draft.chargesCard, let addition = draft.addition {
            // The bar already names the places; its button is Pay, with
            // the amount, as every checkout's.
            return String(format: L10n.string("checkout.payAmount %@"), Money.format(addition.amount, currencyCode: addition.currency))
        }
        if draft.addedCount > 0 {
            return String(format: L10n.string("manage.update.confirmAdd %@"), added)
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
                .disabled(!draft.removing.isEmpty)
                .opacity(draft.removing.isEmpty ? 1 : 0.45)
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
        .disabled(!draft.removing.isEmpty || draft.paidPurchase != nil)
        .sessionsAnimation(value: draft.addedCount)
    }

    /// The bar's figure, never truncated: what adding comes to (the list
    /// price while the quote is on its way), what comes back, or nothing
    /// before anything is staged.
    private func barValue(_ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> String {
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
        if !draft.removing.isEmpty, let release = draft.release {
            if release.refundAmount > 0 {
                return L10n.format("manage.update.back %@", money(release.refundAmount, booking))
            }
            if release.restoredCredits > 0 {
                return L10n.format("manage.update.back %@", L10n.string("booking.creditCount \(release.restoredCredits)"))
            }
            return L10n.string("manage.update.noCharge")
        }
        return ""
    }

    /// The bar's line over its figure, as a new booking's bar names its
    /// basket: the tickets being added ("1× Adult, 1× Student & senior"),
    /// "+1 guest", "−2 people", or the party as it stands.
    private func barLabel(_ draft: UpdateBookingDraft, _ booking: ManagedBooking) -> String {
        if draft.addedCount > 0, !draft.ticketTypes.isEmpty {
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

    /// "+1 guest", "−2 people", or the party as it stands.
    private func changeLabel(_ draft: UpdateBookingDraft) -> String {
        if draft.addedCount > 0 { return L10n.string("manage.update.plusGuests \(draft.addedCount)") }
        if !draft.removing.isEmpty { return L10n.format("manage.update.minusPeople %@", PeopleCount.string(draft.removing.count)) }
        return L10n.string("manage.update.title")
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

    @ViewBuilder
    private func money(_ booking: ManagedBooking, _ draft: UpdateBookingDraft) -> some View {
        if draft.quoting {
            // The quote's own lines, as skeletons, while it is priced: a
            // line's picture and words, then what it comes to.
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
        } else if draft.quoteFailed {
            HStack {
                Text(L10n.string("manage.update.previewFailed"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(brand.criticalColor)
                Button(L10n.string("manage.update.previewRetry")) { draft.requote() }
                    .font(SessionsTypography.caption.weight(.semibold))
            }
        } else if let release = draft.release {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                // Each place given back, with its person.
                ForEach(booking.tickets.filter { draft.removing.contains($0.id) }) { ticket in
                    SessionsSummaryLine(
                        ticket.participantName ?? String(format: L10n.string("manage.update.seatUnnamed %@ %lld"), ticket.typeName ?? L10n.string("manage.update.guest"), ticket.number),
                        value: nil,
                        detail: L10n.string("manage.update.removing"),
                        detailColor: brand.criticalColor,
                        art: .person(name: ticket.participantName ?? "\(ticket.number)", url: ticket.avatarURL, thumbHash: ticket.avatarThumbHash)
                    )
                }
                if release.collectedAmount > 0 {
                    // One line per place the money goes back to — a card by
                    // its brand's art and last four, a gift card — as the
                    // web's summary names it.
                    let shares = release.refundBreakdown.filter { $0.amount > 0 }
                    if shares.isEmpty {
                        if release.refundAmount > 0 {
                            SessionsSummaryLine(L10n.string("manage.update.moneyRefund"), value: money(release.refundAmount, booking), art: .card(brand: nil), tone: .credit)
                        }
                    } else {
                        ForEach(shares, id: \.self) { share in
                            let amount = money(share.amount, booking)
                            SessionsSummaryLine(refundLabel(share), value: amount, art: refundArt(share), tone: .credit)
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
                if release.restoredCredits > 0 {
                    // What goes back on the pass, as the pass's own mini card.
                    SessionsSummaryLine(
                        L10n.string("booking.creditCount \(release.restoredCredits)"),
                        value: nil,
                        detail: L10n.string("manage.update.credits \(release.restoredCredits)"),
                        art: .product(name: booking.businessName ?? "", url: booking.businessIconURL)
                    )
                }
                note(L10n.string(booking.status == "waitlisted" ? "manage.update.keepsQueued" : "manage.update.keeps"))
            }
        } else if let addition = draft.addition {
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
                        // What is due stands apart under a rule, as the
                        // web's payment summary sets its total, marked with
                        // the card that pays it.
                        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
                        dueLine(bill.due.label, format(bill.due.cents), draft)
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
                        dueLine(L10n.string("manage.update.moneyDueNow"), format(addition.amount), draft)
                    }
                } else {
                    // Nothing to pay: the session, with the guests it adds.
                    SessionsSummaryLine(
                        title,
                        value: L10n.string("manage.update.noCharge"),
                        detail: changeLabel(draft),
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
    }

    /// What is due now, strong, led by the card that pays it: the test card's
    /// brand at a business in test mode, a plain card otherwise (the payment
    /// sheet picks the real one).
    private func dueLine(_ label: String, _ value: String, _ draft: UpdateBookingDraft) -> some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            SessionsCardBrandTile(brand: draft.isTestMode ? "visa" : nil)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(SessionsTypography.rowTitleStrong)
                if draft.isTestMode {
                    Text("Visa •••• \(draft.testCard.last4)")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer()
            Text(value)
                .font(SessionsTypography.rowTitleStrong)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    /// A refund's picture: the card it goes back to, the gift card, or the
    /// money the business hands back itself.
    private func refundArt(_ share: SeatReleasePreview.Refund) -> SessionsSummaryArt {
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

    /// "Refund to •••• 4242" beside the card's own art (never the brand in
    /// words), "Refund to gift card •••• ABCD", "Returned the way you paid"
    /// (money the business took outside Sessions and hands back itself), or
    /// "Refund".
    private func refundLabel(_ share: SeatReleasePreview.Refund) -> String {
        if let card = share.card, let last4 = card.last4 {
            return String(format: L10n.string("manage.update.moneyRefundTo %@"), "•••• \(last4)")
        }
        if share.source == "giftCard" {
            if let last4 = GiftCardCodeLabel.last4(share.giftCardCode) {
                return String(format: L10n.string("manage.update.moneyRefundGiftCardCode %@"), last4)
            }
            return L10n.string("manage.update.moneyRefundGiftCard")
        }
        if share.source == "external" {
            return L10n.string("manage.update.moneyRefundExternal")
        }
        return L10n.string("manage.update.moneyRefund")
    }

    /// The label as VoiceOver reads it: a card by its brand ("Refund to Visa
    /// ending in 4242"), since the art says it on screen.
    private func spokenRefundLabel(_ share: SeatReleasePreview.Refund) -> String {
        if let card = share.card, let last4 = card.last4 {
            return String(format: L10n.string("manage.update.moneyRefundTo %@"), PaymentCardLabel.spoken(brand: card.brand, last4: last4))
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
