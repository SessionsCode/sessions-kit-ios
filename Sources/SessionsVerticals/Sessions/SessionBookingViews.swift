import SwiftUI
import SessionsLiveSurfaces
import SessionsDesignSystem
import SessionsModels

// MARK: - Booking one session

/// The "Your booking" sheet, stacked over the session: who is coming and
/// where they sit, ticket types, the business's questions — and, when there
/// is nothing to choose, how to pay. With choices to make, Continue stacks
/// the checkout over it. The session's own details stay on the screen
/// beneath, so this one leads with what is being booked: the class, the
/// day, start to end, and the room.
public struct SessionBookingView: View {
    let sessionId: ID
    let title: String

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sessionsAssetOrigin) private var assetOrigin
    @State private var model: SessionBookingModel?
    /// The first load has started; it runs once per page.
    @State private var loadStarted = false
    @State private var checkingOut = false
    /// The summary card has scrolled away: the bar keeps a line of it.
    @State private var summaryGone = false
    /// Told as soon as a place is booked, while this sheet still covers
    /// whatever is beneath it, so that can be settled before this leaves.
    private let onBooked: (() -> Void)?
    /// Closes the sheet this is the root of; nil when it is pushed. A sheet
    /// gets a close button until it books, then the confirmation's Done, and
    /// the confirmation sizes the sheet to itself.
    private let onClose: (() -> Void)?

    public init(sessionId: ID, title: String, onBooked: (() -> Void)? = nil, onClose: (() -> Void)? = nil) {
        self.sessionId = sessionId
        self.title = title
        self.onBooked = onBooked
        self.onClose = onClose
    }

    /// The booking landed (or joined the waitlist): its outcome is the page.
    /// Booked, once the pressed button has played its check.
    private var showsOutcome: Bool {
        model?.showsOutcome ?? false
    }

    /// The booked or waitlisted sheet's bar, for VoiceOver only: the session.
    private var outcomeBarTitle: String {
        model?.detail?.title.nilIfBlank ?? title
    }

    public var body: some View {
        Group {
            if let model {
                LoadingView(model.status, retry: { Task { await model.load() } }) { detail in
                    // The outcome belongs to this sheet: a stacked checkout
                    // closes on its own once the booking completes.
                    if model.showsOutcome {
                        // The outcome's own Done, in the bar, is the way out.
                        BookingOutcomeView(model: model, fitsSheet: onClose != nil) { dismiss() }
                    } else {
                        content(model, detail)
                    }
                } empty: {
                    EmptyView()
                } skeleton: {
                    SessionBookingSkeleton()
                }
            } else {
                SessionBookingSkeleton()
            }
        }
        .background(brand.surfaceSecondaryBackground)
        // The business's icon comes back host-relative, and a sheet doesn't
        // inherit the origin the app sets on its tabs: without it the summary
        // card's and the pass card's mark fell back to the name's initials.
        .environment(\.sessionsAssetOrigin, assetOrigin ?? host.webOrigin)
        // The step names itself in the bar; the summary card under it says
        // what is being booked. The outcome draws its own heading under the
        // cover, so its bar shows no title, but still carries the session's
        // name: a sheet's bar with none, VoiceOver reads as SwiftUI's class
        // name.
        .navigationTitle(showsOutcome ? Text(verbatim: outcomeBarTitle) : Text(L10n.string("session.yourBooking")))
        #if os(iOS)
        .toolbar(removing: showsOutcome ? .title : nil)
        .navigationBarTitleDisplayMode(.inline)
        // Solid, so a long page doesn't scroll under the clock and back
        // button; the confirmation's hero runs up under the bar instead.
        .toolbarBackground(brand.surfaceSecondaryBackground, for: .navigationBar)
        .toolbarBackground(showsOutcome ? .automatic : .visible, for: .navigationBar)
        #endif
        .toolbar {
            if let onClose, !showsOutcome {
                SessionsCloseToolbarItem(action: onClose)
            }
            // "Your booking", centred, and under it what is booked on one
            // line once the summary card that says it has gone under the
            // bar: one heading of fixed styles in every state, never the
            // system subtitle, which moves the title aside and restyles both
            // as the order summary rises.
            if !showsOutcome {
                ToolbarItem(placement: .principal) {
                    BookingSheetHeading(detail: summaryGone ? model?.detail : nil)
                }
            }
        }
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = SessionBookingModel(host: host, sessionId: sessionId) } }
        .task {
            // Loads once, as before the model was made on appear: coming
            // back from checkout keeps the page as it stands.
            guard !loadStarted else { return }
            loadStarted = true
            let model = self.model ?? SessionBookingModel(host: host, sessionId: sessionId)
            self.model = model
            await model.load()
        }
        .onDisappear {
            if !checkingOut { model?.releaseHolds() }
        }
        .onChange(of: model?.phase) { _, phase in
            if phase == .booked || phase?.isWaitlisted == true { onBooked?() }
            // Booked: on the Lock Screen until it starts, and on the widgets.
            if phase == .booked, let model, let next = model.nextBooking {
                #if os(iOS)
                let iconURL = model.detail?.businessIconURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
                BookingSurfaces.booked(next, brand: brand, iconURL: iconURL)
                #endif
            }
        }
        // The confirmation code arrives a beat after the booking lands.
        .onChange(of: model?.confirmationCode) { _, code in
            guard code != nil, model?.phase == .booked, let next = model?.nextBooking else { return }
            #if os(iOS)
            BookingSurfaces.booked(next, brand: brand, iconURL: nil)
            #endif
        }
        .sheet(isPresented: $checkingOut, onDismiss: {
            guard let model else { return }
            Task { await model.load() }
        }) {
            if let model {
                // A sheet doesn't inherit the brand's colour scheme; pass it on.
                SessionCheckoutSheet(model: model)
                    .environment(host)
                    .environment(\.sessionsAssetOrigin, assetOrigin ?? host.webOrigin)
                    .brandedSheet(brand)
            }
        }
    }

    /// An activity's image URLs are host-relative; resolve them on the app's origin.
    private func absolutePoster(_ detail: BookableSession) -> URL? {
        detail.posterURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
    }

    /// What is being booked. Stacked over the session, the card is the way
    /// back to it: a trailing chevron, and a tap closes this sheet onto the
    /// session beneath rather than opening it again. Pushed as a page of its
    /// own, it is only the card.
    @ViewBuilder
    private func summaryCard(_ detail: BookableSession) -> some View {
        let posterURL = detail.isPerformance ? absolutePoster(detail) : nil
        if let onClose {
            Button(action: onClose) {
                BookingSummaryCard(detail: detail, posterURL: posterURL) {
                    Image(systemName: "chevron.right")
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(brand.surfacePrimaryTextSubdued)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.string("session.summaryBack"))
        } else {
            BookingSummaryCard(detail: detail, posterURL: posterURL)
        }
    }

    @ViewBuilder
    private func content(_ model: SessionBookingModel, _ detail: BookableSession) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // The step leads with what it books, as one card — who runs
                // it, when start to end, where — under the bar's "Your
                // booking", so the stacked sheets never read the class twice.
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    // A production's poster leads; a class leads with who
                    // runs it, never its photo (the web's `resolveSessionPoster`).
                    summaryCard(detail)
                    // "Few left" and "20+" in one row, the photo-ID line
                    // under them both.
                    AdmissionAgeFact(detail.admissionAge) {
                        AvailabilityTag(
                            availability: detail.availability,
                            waitlistEnabled: detail.waitlistEnabled,
                            hasOwnPlace: model.hasOwnPlace
                        )
                    }
                }
                // Room above and below the card, so it stands apart from
                // the bar and from the choices under it.
                .padding(.top, SessionsSpacing.sm)
                .padding(.bottom, SessionsSpacing.xs)
                // Gone under the bar, the bar says what it booked.
                .onScrollVisibilityChange(threshold: 0.2) { visible in
                    if summaryGone == visible { summaryGone = !visible }
                }

                if detail.myBookingStatus == "waitlisted" {
                    Label(
                        detail.showsWaitlistPosition
                            ? detail.myWaitlistPosition.map { String(format: L10n.string("session.waitlist.position %lld"), $0) } ?? L10n.string("session.waitlist.onIt")
                            : L10n.string("session.waitlist.onIt"),
                        systemImage: "hourglass"
                    )
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(brand.accentTextColor)
                } else if detail.myBookingStatus == "offered" {
                    Label(L10n.string("session.waitlist.offered"), systemImage: "sparkles")
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.accentTextColor)
                } else if let admissions = detail.bookedAdmissions, !detail.isTicketed {
                    Label(L10n.string("session.booked"), systemImage: "checkmark.circle.fill")
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.accentTextColor)
                        .accessibilityValue(ticketsLabel(admissions))
                }

                if detail.soldOut && detail.waitlistEnabled && model.joinsWaitlist {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Label(L10n.string("session.waitlist.full"), systemImage: "person.3.sequence.fill")
                            .font(SessionsTypography.rowTitleStrong)
                        Text(detail.waitlistAutomatic
                            ? L10n.string("session.waitlist.hint.automatic")
                            : L10n.string("session.waitlist.hint"))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                } else if detail.soldOut && !detail.waitlistEnabled {
                    notice(L10n.string("showtimes.soldOut"), systemImage: "xmark.circle")
                } else if !detail.registrationOpen {
                    notice(L10n.string("showtimes.notOnSale"), systemImage: "clock")
                }

                if let place = model.waitingRoom, model.inWaitingRoom {
                    WaitingRoomCard(place: place)
                } else if model.inWaitingRoom {
                    WaitingRoomCard(place: .joining)
                } else {
                    if let deadline = model.admissionDeadline {
                        Text(String(format: L10n.string("waitingRoom.admitted %@"), SessionsDateFormat.time(deadline)))
                            .font(SessionsTypography.rowTitleStrong)
                    }
                    let showsSeats = !detail.sections.isEmpty && !detail.soldOut && !model.joinsWaitlist
                    // Seat-driven, the map comes first and the steppers
                    // count its seats, as on the web.
                    if showsSeats, model.seatDriven {
                        SeatPicker(model: model, detail: detail)
                    }
                    if !detail.ticketTypes.isEmpty {
                        TicketPicker(model: model)
                    }
                    // Not under the checkout: a renewal that found fewer left
                    // is said there, and this waits for the way back. Not a
                    // second "sold out" beside the session's own notice, nor
                    // beside Join waitlist.
                    if let left = model.placeHold.refusedPlacesLeft, !checkingOut,
                       left > 0 || !detail.soldOut, !model.joinsWaitlist {
                        PlaceHoldRefusal(model: model, detail: detail, left: left)
                            .id(PlaceHoldRefusal.anchor)
                    }

                    if showsSeats, !model.seatDriven {
                        SeatPicker(model: model, detail: detail)
                    }

                    if showsCheckout(model, detail) {
                        if model.showsPartyList {
                            BookingPartyList(model: model, detail: detail)
                        }
                        // The party list's first row carries the You / Guest
                        // switch, and a guest's details sit on their row. A
                        // child the viewer manages is picked here, beside it,
                        // as Android and the web's "Who are you registering?" do.
                        if !model.showsPartyList || !detail.familyMembers.isEmpty,
                           model.attendeeOptions.count > 1 || model.attendee != .myself {
                            AttendeePicker(model: model, detail: detail)
                        }
                        if !model.form.visibleBlocks.isEmpty {
                            RegistrationFormView(form: model.form, businessName: detail.businessName)
                        }
                    }

                    // Nothing to choose: how to pay sits on this sheet too.
                    // What it comes to: the bar's total grows into it,
                    // as on the web: never a second summary in the body.
                    if paysInline(model, detail) {
                        CheckoutPaymentFields(model: model)
                    }
                }

                // No description, trailer or lineup here: the session
                // beneath is where they are, and the card above goes back
                // to it, as the web's booking step does.
            }
            .padding()
            .sessionsAnimation(value: model.placeHold.refusedPlacesLeft)
            .sessionsAnimation(value: model.showsPartyList)
            .dismissesKeyboardOnTap()
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        // Continue sits in the bar below; its refusal may be above the fold.
        .onChange(of: model.placeHold.refusedPlacesLeft) { _, left in
            guard left != nil else { return }
            withAnimation { proxy.scrollTo(PlaceHoldRefusal.anchor, anchor: .center) }
        }
        }
        .refreshable { await model.load() }
        // A sellout on-sale: wait in the session's line before picking. Ends
        // when the buyer is admitted or leaves the screen.
        .task(id: model.inWaitingRoom) {
            if model.inWaitingRoom { await model.waitInLine() }
        }
        // The line's milestones, said once each: never on every poll.
        .onChange(of: model.admissionDeadline) { _, deadline in
            guard let deadline else { return }
            AccessibilityNotification.Announcement(
                String(format: L10n.string("waitingRoom.admitted %@"), SessionsDateFormat.time(deadline))
            ).post()
        }
        // Paying here holds a capped session's places as the payment opens,
        // as Continue does on the way to a stacked checkout.
        // A guest joining or leaving holds again for the whole party.
        .task(id: InlineHoldKey(paysInline: paysInline(model, detail), places: model.placesCount, fresh: model.loadedFresh)) {
            if paysInline(model, detail) { await model.holdPlacesForInlinePay() }
        }
        // Paying here: the pay bar, which grows into the order summary when
        // its header is tapped; Pay says the amount.
        .sessionsSummaryTray(
            isPresented: Binding(get: { model.showsOrderSummary }, set: { model.showsOrderSummary = $0 }),
            isBarShown: paysInline(model, detail),
            isEnabled: !model.joinsWaitlist,
            isBusy: model.showsCheckoutProgress,
            // A guest's name being typed: the bar sinks under the keyboard
            // rather than riding up over the party.
            tucksUnderKeyboard: true,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            // The total is the bar's, right under it: never said twice.
            // What pays reads first; the class line is quiet and dateless,
            // as the summary card above says when.
            BookingPaymentSummary(model: model, detail: detail, showsTotal: false, quietItems: true)
        } bar: {
            CheckoutPayBar(model: model, close: { dismiss() }, changeOrder: { model.changeOrder() })
        }
        // With choices: Continue's bar, whose total grows into the order
        // summary the same way, its count crossing over into "Summary".
        .sessionsSummaryTray(
            isPresented: Binding(get: { model.showsOrderSummary }, set: { model.showsOrderSummary = $0 }),
            isBarShown: !paysInline(model, detail) && showsCheckout(model, detail),
            // An empty ticket basket has nothing to itemize.
            isEnabled: !model.joinsWaitlist && (detail.ticketTypes.isEmpty || model.tickets.partySize > 0),
            isBusy: model.placeHold.holding,
            tucksUnderKeyboard: true,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            // The total is the bar's, right under it: never said twice.
            // What pays reads first; the class line is quiet and dateless,
            // as the summary card above says when.
            BookingPaymentSummary(model: model, detail: detail, showsTotal: false, quietItems: true)
        } bar: {
            if !paysInline(model, detail), showsCheckout(model, detail) {
                let opensSummary = !model.joinsWaitlist && (detail.ticketTypes.isEmpty || model.tickets.partySize > 0)
                // No hairline while the order summary stands on the bar: the
                // two are one surface.
                SessionsActionBar(showsHairline: !model.placeHold.holding && !model.showsOrderSummary) {
                    SessionsSummaryToggle(
                        // How many places, over what they come to ("1 place
                        // · 1 credit"), as the web's bar says it: never the
                        // class, which the card above names. A show's basket
                        // names its bands: "2× Adult, 1× Senior".
                        detail.ticketTypes.isEmpty
                            ? model.barCount ?? detail.placeCountLabel(1)
                            : ticketBandSummary(model.tickets) ?? detail.placeCountLabel(0),
                        // A class: the amount due the order summary
                        // totals, so the two never disagree. Tickets:
                        // the picker's own list-price total, never
                        // the checkout's taxed quote, which outlives
                        // it. Nothing picked yet isn't "Free".
                        // Places a pass pays for are credits, never a dollar figure.
                        value: detail.ticketTypes.isEmpty
                            ? model.creditTotal(money: host.money) ?? (model.giftCardPaysInFull ? host.money(0) : host.moneyOrFree(model.amountDue))
                            : host.money(model.tickets.partySize == 0 ? 0 : model.pickerTotal),
                        isPresented: Binding(get: { model.showsOrderSummary }, set: { model.showsOrderSummary = $0 }),
                        isEnabled: opensSummary,
                        accessibilityHint: L10n.string("booking.orderSummary.hint")
                    )
                } action: {
                    // Signed out, Continue signs the viewer in first, reloads
                    // the session as them (their own place, attendee options,
                    // passes) and then opens the checkout — picks and held
                    // seats survive the reload.
                    Button {
                        // Continue puts the order summary away: Checkout,
                        // stacked over this, opens with its own put away.
                        model.showsOrderSummary = false
                        // A guest at a business that takes them checks out
                        // with their details instead of signing in.
                        if host.isSignedIn || model.guest != nil {
                            continueToCheckout(model)
                        } else {
                            host.requestSignIn(for: .book(detail.title, on: detail.startAt, with: detail.businessName)) {
                                Task {
                                    await model.load()
                                    // Judge the *reloaded* session: signed in,
                                    // the viewer may already hold their place
                                    // (a self-only session then offers no
                                    // attendee, and the bar disappears).
                                    // With nothing to choose, the payment is
                                    // now on this sheet, under their thumb.
                                    guard let fresh = model.detail,
                                          showsCheckout(model, fresh),
                                          model.hasCheckoutStep,
                                          continueEnabled(model, fresh) else { return }
                                    continueToCheckout(model)
                                }
                            }
                        }
                    } label: {
                        Text(BookableSession.primaryActionLabel(
                            inWaitingRoom: model.inWaitingRoom,
                            joinsWaitlist: model.joinsWaitlist
                        ))
                    }
                    // Places on a capped session are held before checkout
                    // opens; say so while it's in flight instead of sitting
                    // dead and grey. The same while the kept answer waits for
                    // the fresh read.
                    .buttonStyle(.sessions(.primary, isLoading: model.placeHold.holding || !model.loadedFresh))
                    .disabled(model.inWaitingRoom || !continueEnabled(model, detail))
                }
            }
        }
    }

    /// Whether the bottom bar offers a checkout at all: registration open, a
    /// place (or the waitlist) left, and someone the viewer can book for.
    private func showsCheckout(_ model: SessionBookingModel, _ detail: BookableSession) -> Bool {
        detail.registrationOpen && (!detail.soldOut || detail.waitlistEnabled) && !model.attendeeOptions.isEmpty
    }

    private func continueEnabled(_ model: SessionBookingModel, _ detail: BookableSession) -> Bool {
        // Drawn from the kept answer, Continue waits for the fresh read, as
        // Pay does: a capped session would hold places on the kept detail.
        guard model.loadedFresh else { return false }
        if !detail.ticketTypes.isEmpty && model.tickets.partySize == 0 { return false }
        // Not the place hold: Continue spins at full strength while it is
        // in flight, and the model ignores a second tap.
        return model.seatReady && model.choicesReady && !model.isHolding
    }

    /// The booking has nothing to choose, or nothing to pay (a free
    /// session's checkout would be an empty sheet), so this sheet holds the
    /// payment rather than stacking a checkout over it — once the viewer can
    /// pay: signed in, or a guest at a business that takes them.
    private func paysInline(_ model: SessionBookingModel, _ detail: BookableSession) -> Bool {
        showsCheckout(model, detail) && !model.hasCheckoutStep && !model.inWaitingRoom
            && (host.isSignedIn || model.guest != nil)
    }

    /// Holds the places first on a capped session; a refusal keeps the buyer
    /// here with what is left.
    private func continueToCheckout(_ model: SessionBookingModel) {
        Task {
            if await model.continueToCheckout() { checkingOut = true }
        }
    }

    private func notice(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(SessionsTypography.rowTitleStrong)
            .foregroundStyle(Color.sessionsSubduedText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sessionsCardSurface(padding: SessionsSpacing.md)
    }
}

/// The booking sheet's heading in its bar: "Your booking", and under it,
/// once the summary card has scrolled away, the class, the day and the start
/// on one line. The class gives way first, so the start always shows
/// ("Full Body TRE… · sam. 19 déc. · 9 h 30").
private struct BookingSheetHeading: View {
    /// The session, while its one line shows; nil for the title alone.
    let detail: BookableSession?

    var body: some View {
        VStack(spacing: 1) {
            Text(L10n.string("session.yourBooking"))
                .font(.headline)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                BookingOneLineText(detail: detail)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .transition(.opacity)
            }
        }
        .multilineTextAlignment(.center)
        .sessionsAnimation(value: detail == nil)
        .accessibilityElement(children: .combine)
    }
}

/// What is booked on one line: the class, then its day and start. Short of
/// room, the class truncates and the when stays whole.
struct BookingOneLineText: View {
    let detail: BookableSession

    var body: some View {
        HStack(spacing: 0) {
            if let title = detail.title.nilIfBlank {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: "·")
                    .padding(.horizontal, 4)
                    .fixedSize()
            }
            Text(detail.bookingWhen)
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.bookingOneLine)
    }
}

/// The buyer's place in a sellout on-sale's waiting room, where the ticket
/// picker will be once their turn comes — the web's queue screen.
struct WaitingRoomCard: View {
    let place: WaitingRoomPlace

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            Group {
                if case .waiting(let position, _) = place {
                    Text(position, format: .number)
                        .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                } else {
                    ProgressView()
                }
            }
            .frame(width: 52, height: 52)
            .foregroundStyle(brand.accentTextColor)
            .background(brand.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: brand.radii.nested.md, style: .continuous))

            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(title).font(SessionsTypography.rowTitleStrong)
                if case .waiting(let position, let seconds) = place {
                    // One line of facts, as the web row has: who is ahead, how long.
                    Text("\(position <= 1 ? L10n.string("waitingRoom.next") : L10n.string("waitingRoom.ahead \(position - 1)")) · \(waitLabel(seconds))")
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                Text(L10n.string("waitingRoom.body"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, SessionsSpacing.xs)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if case .waiting = place { return L10n.string("waitingRoom.heading") }
        return L10n.string("waitingRoom.joining")
    }

    private func waitLabel(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded(.up))
        return minutes <= 1
            ? L10n.string("waitingRoom.waitUnderMinute")
            : L10n.string("waitingRoom.waitMinutes \(minutes)")
    }
}

/// "Few left" / "1 left" / "Sold out" / "Waitlist", as the web's session tags
/// read. Renders nothing for a session with room to spare.
public struct AvailabilityTag: View {
    let availability: SessionAvailability?
    let waitlistEnabled: Bool
    let hasOwnPlace: Bool

    @Environment(\.brandTheme) private var brand

    public init(availability: SessionAvailability?, waitlistEnabled: Bool, hasOwnPlace: Bool) {
        self.availability = availability
        self.waitlistEnabled = waitlistEnabled
        self.hasOwnPlace = hasOwnPlace
    }

    /// From the wire value of `Session.availability`.
    public init(availability: String?, waitlistEnabled: Bool, hasOwnPlace: Bool) {
        self.init(
            availability: availability.flatMap(SessionAvailability.init(rawValue:)),
            waitlistEnabled: waitlistEnabled,
            hasOwnPlace: hasOwnPlace
        )
    }

    static func label(availability: SessionAvailability?, waitlistEnabled: Bool, hasOwnPlace: Bool) -> String? {
        switch availability {
        case .soldOut:
            return waitlistEnabled && !hasOwnPlace ? L10n.string("session.tag.waitlist") : L10n.string("showtimes.soldOut")
        case .lastSpot: return L10n.string("session.tag.lastSpot")
        case .fewLeft: return L10n.string("session.tag.fewLeft")
        case .open, nil: return nil
        }
    }

    public var body: some View {
        if let label = Self.label(availability: availability, waitlistEnabled: waitlistEnabled, hasOwnPlace: hasOwnPlace) {
            TagLabel(label, strong: availability == .soldOut || availability == .lastSpot)
        }
    }
}

/// The availability tag's pill, for any short state beside a name — a session's
/// "Few left", a ticket type's "2 left" or "Sold out".
struct TagLabel: View {
    let text: String
    let strong: Bool

    @Environment(\.brandTheme) private var brand

    init(_ text: String, strong: Bool) {
        self.text = text
        self.strong = strong
    }

    var body: some View {
        Text(text)
            .font(SessionsTypography.caption.weight(strong ? .bold : .semibold))
            .padding(.horizontal, SessionsSpacing.sm)
            .padding(.vertical, 2)
            .foregroundStyle(brand.accentTextColor)
            .background(brand.accentColor.opacity(strong ? 0.2 : 0.1), in: brand.radii.roundShape)
    }
}

/// A ticket type's price line on the picker: the all-in price alone. On a
/// group rate, what a set costs and each ticket in it (the stepper adds a
/// whole set). The fee inside it is ``ticketFeeLine(_:money:)``'s own line.
func ticketPriceLine(
    _ type: TicketType,
    money: (Int) -> String,
    moneyOrFree: (Int) -> String
) -> String {
    type.soldInSets
        ? String(
            format: L10n.string("showtimes.groupPrice %@ %lld %@"),
            money(type.setPrice), type.quantityStep, money(type.unitPrice)
        )
        : moneyOrFree(type.unitPrice)
}

/// The subdued line under a ticket type's price saying what part of it is a
/// fee — "Includes $2.50 booking fee". The fee is charged per ticket, so a
/// group rate (priced per set) says "each".
func ticketFeeLine(_ type: TicketType, money: (Int) -> String) -> String? {
    guard type.feeAmount > 0 else { return nil }
    let name = feeNameInSentence(type.feeName ?? L10n.string("session.ticketFee"))
    return String(
        format: L10n.string(type.soldInSets ? "showtimes.includesFeeEach %@ %@" : "showtimes.includesFee %@ %@"),
        money(type.feeAmount), name
    )
}

/// A fee's name inside a sentence: "Booking fee" reads "booking fee", while a
/// name that opens on an acronym ("HST", "GST levy") keeps its capitals.
func feeNameInSentence(_ name: String) -> String {
    let letters = name.prefix { !$0.isWhitespace }.filter(\.isLetter)
    guard let first = name.first, !(letters.count >= 2 && letters.allSatisfy(\.isUppercase)) else { return name }
    return first.lowercased() + name.dropFirst()
}

func ticketsLabel(_ count: Int) -> String {
    L10n.string("showtimes.tickets \(count)")
}

/// The most bands the bar names before the rest become "+N more", as on the
/// web and Android.
let ticketBandSummaryLimit = 2

/// A ticket basket in one short line for the bar over its total: each band
/// picked, in the picker's order — "2× Adult, 1× Student & senior" — the rest
/// counted past two bands ("+1 more"), as the web's `ticketBandSummary`. Nil
/// with nothing picked.
func ticketBandSummary(_ tickets: TicketSelection) -> String? {
    let picked = tickets.types.filter { tickets.quantity($0) > 0 }
    guard !picked.isEmpty else { return nil }
    let named = picked.prefix(ticketBandSummaryLimit).map { type in
        // A rate sold in sets has a number in its own name: "4 × Group of
        // 4" reads as sixteen.
        type.soldInSets
            ? L10n.format("booking.ticketSetLine %lld %@", tickets.quantity(type), type.name)
            : L10n.format("booking.ticketLine %lld %@", tickets.quantity(type), type.name)
    }
    .joined(separator: ", ")
    let rest = picked.count - ticketBandSummaryLimit
    return rest > 0 ? L10n.string("booking.ticketBandsMore \(named) \(rest)") : named
}

/// A seat as VoiceOver reads it: a wheelchair space and a companion seat
/// sold with one say so, as the web map's labels do.
func seatAccessibilityLabel(_ seat: Seat) -> String {
    switch seat.state {
    case .owned:
        return String(format: L10n.string("showtimes.seatYours %@"), seat.label)
    case .withheld where seat.free && seat.isPairedCompanion:
        return String(format: L10n.string("showtimes.companionNotForSale %@"), seat.label)
    case .withheld:
        return String(format: L10n.string("showtimes.seatWithheld %@"), seat.label)
    case .unavailable:
        return String(format: L10n.string("showtimes.seatUnavailable %@"), seat.label)
    case .available, .selected:
        break
    }
    if let space = seat.pairedSpaceLabel {
        return String(format: L10n.string("showtimes.companionPaired %@ %@"), seat.label, space)
    }
    if seat.wheelchair {
        return String(format: L10n.string("showtimes.wheelchairSpace %@"), seat.label)
    }
    return String(format: L10n.string("showtimes.seat %@"), seat.label)
}

/// "Seat E11", or "Seats W1, C1" for a wheelchair space and its companion. A
/// class's places are spots: "Spots 18 and 27".
func seatsLabel(_ labels: [String], spots: Bool = false) -> String? {
    switch labels.count {
    case 0: nil
    case 1: String(format: L10n.string(spots ? "showtimes.spot %@" : "showtimes.seat %@"), labels[0])
    default:
        // A class's spots read in number order, however the party picked them.
        String(
            format: L10n.string(spots ? "showtimes.spots %@" : "showtimes.seats %@"),
            L10n.names(
                spots ? labels.sorted { $0.localizedStandardCompare($1) == .orderedAscending } : labels,
                width: .narrow
            )
        )
    }
}

/// Quantity steppers per ticket type, capped the way the web caps them.
private struct TicketPicker: View {
    @Bindable var model: SessionBookingModel

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            // No heading, as on the web: the map or the summary above says
            // what the steppers are for, and Update booking's read the same.
            VStack(spacing: 0) {
                // Closed types the business keeps listed sit in their place,
                // with their price and no stepper.
                ForEach(model.tickets.rows) { type in
                    row(type)
                    if type.id != model.tickets.rows.last?.id { Divider() }
                }
            }
            .sessionsCardSurface(padding: SessionsSpacing.md)
            // A hand-off's quote, until its seats are picked: the types read
            // 0 until then, and this says what the first seats will be.
            if let note = model.ticketQuoteNote {
                Text(note)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
    }

    private func row(_ type: TicketType) -> some View {
        let quantity = model.tickets.quantity(type)
        let ceiling = model.tickets.ceiling(type)
        return HStack(spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                // How many are left, and that none are, is the type's state: a
                // tag on the name, as the web picker shows it. A per-order cap
                // is a rule and keeps its line below.
                HStack(spacing: SessionsSpacing.sm) {
                    // A closed tier reads as greyed out: its name and price
                    // muted, beside the Sold out / Sales ended tag.
                    Text(type.name).font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(type.closed == nil ? Color.primary : Color.sessionsSubduedText)
                    switch model.tickets.note(type) {
                    case .some(let note) where note == .soldOut || note == .ended:
                        TagLabel(noteText(note), strong: true)
                    case .some(.left(let count)):
                        TagLabel(noteText(.left(count)), strong: false)
                    default:
                        EmptyView()
                    }
                }
                Text(priceText(type))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(type.closed == nil ? Color.primary : Color.sessionsSubduedText)
                if let fee = ticketFeeLine(type, money: host.money) {
                    Text(fee)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if type.closed == nil, let description = type.description {
                    Text(description)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if case .max(let count) = model.tickets.note(type) {
                    Text(noteText(.max(count)))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: 0)
            if type.closed == nil {
                stepper(type, quantity: quantity, ceiling: ceiling)
            }
        }
        .padding(.vertical, SessionsSpacing.sm)
    }

    private func priceText(_ type: TicketType) -> String {
        ticketPriceLine(type, money: host.money, moneyOrFree: host.moneyOrFree)
    }

    @ViewBuilder
    private func stepper(_ type: TicketType, quantity: Int, ceiling: Int) -> some View {
        // Still while Continue holds: the hold answers the count it asked for.
        // Seat-driven, + picks a seat beside the party and − lets the
        // one at its edge go.
        stepButton("minus", enabled: quantity > 0 && !model.placeHold.holding && !model.isHolding) {
            if model.seatDriven {
                Task { await model.removeSeatTicket(type) }
            } else {
                model.tickets.decrement(type)
            }
        }
            .accessibilityLabel(type.quantityStep > 1
                ? String(format: L10n.string("showtimes.removeSet %lld %@"), type.quantityStep, type.name)
                : String(format: L10n.string("showtimes.remove %@"), type.name))
        Text("\(quantity)")
            .font(SessionsTypography.rowTitleStrong.monospacedDigit())
            .frame(minWidth: 24)
            .accessibilityLabel(String(format: L10n.string("showtimes.quantity %@ %lld"), type.name, quantity))
        stepButton("plus", enabled: quantity < ceiling && !model.placeHold.holding && (!model.seatDriven || model.canAddSeatTicket)) {
            if model.seatDriven {
                Task { await model.addSeatTicket(type) }
            } else {
                model.tickets.increment(type)
            }
        }
            .accessibilityLabel(type.quantityStep > 1
                ? String(format: L10n.string("showtimes.addSet %lld %@"), type.quantityStep, type.name)
                : String(format: L10n.string("showtimes.add %@"), type.name))
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        TicketStepButton(symbol: symbol, enabled: enabled, action: action)
    }

    private func noteText(_ note: TicketSelection.Note) -> String {
        switch note {
        case .soldOut: L10n.string("showtimes.soldOut")
        case .ended: L10n.string("showtimes.salesEnded")
        case .left(let count): L10n.string("booking.left \(count)")
        case .max(let count): String(format: L10n.string("showtimes.maxPerOrder %lld"), count)
        }
    }
}

/// A ticket stepper's round − or +, drawn at 36pt and tapped at 44pt: the
/// booking step's, and Update booking's, which read the same.
struct TicketStepButton: View {
    let symbol: String
    let enabled: Bool
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
                .foregroundStyle(enabled ? brand.accentTextColor : Color.sessionsSubduedText)
                .background(brand.radii.roundShape.fill(brand.accentColor.opacity(enabled ? 0.12 : 0.05)))
                // Drawn at 36pt, tapped at 44pt.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Section list, then the chosen section's seats.
struct SeatPicker: View {
    @Bindable var model: SessionBookingModel
    let detail: BookableSession

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    /// Where VoiceOver lands when Try again draws the map.
    @AccessibilityFocusState private var mapFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The map is drawn: live, or the session page's kept read of the room
    /// while this sheet's own seats load.
    private var showsMap: Bool {
        model.seatsLoad == .loaded || (model.seatsLoad == .loading && model.layoutFromKeptAnswer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            // A multi-seat pick has its own sheet, titled "Choose seats".
            if !model.picksMany {
                // A theatre's seats, a studio's spots: "Choose your spot",
                // "Choose your spots" once the party is more than one, as
                // every client says it.
                SectionHeader(model.seatDriven || model.showsPartyList || detail.requiresSeat
                    ? BookableSession.chooseSeatsHeading(many: model.placesCount > 1, saysTickets: detail.saysTicketsForPlaces)
                    : L10n.string("showtimes.seating"))
            }
            if !detail.opensSectionFirst {
                seats(nil)
                if detail.sections.count > 1 {
                    // Under the whole house, each section's availability and price.
                    VStack(spacing: 0) {
                        ForEach(detail.sections) { section in
                            sectionRow(section, interactive: false)
                            if section.id != detail.sections.last?.id { Divider() }
                        }
                    }
                    .sessionsCardSurface(padding: SessionsSpacing.md)
                }
            } else if let section = model.selectedSection {
                if detail.sections.count > 1 {
                    Button {
                        model.showAllSections()
                    } label: {
                        Label(L10n.string("showtimes.allSections"), systemImage: "chevron.left")
                            .font(SessionsTypography.rowSubtitle)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(brand.accentTextColor)
                }
                seats(section)
            } else {
                VStack(spacing: 0) {
                    ForEach(detail.sections) { section in
                        sectionRow(section)
                        if section.id != detail.sections.last?.id { Divider() }
                    }
                }
                .sessionsCardSurface(padding: SessionsSpacing.md)
            }
        }
    }

    @ViewBuilder
    private func sectionRow(_ section: SeatSection, interactive: Bool = true) -> some View {
        if interactive {
            Button {
                Task { await model.selectSection(section.id) }
            } label: {
                sectionRowContent(section, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(!(section.assigned && section.available > 0))
        } else {
            sectionRowContent(section, interactive: false)
        }
    }

    /// General admission, sold out, or a small count of what is left — a
    /// section never says "211 of 300 available" (``RemainingCount``).
    private func sectionCaption(_ section: SeatSection) -> String? {
        guard section.assigned else { return L10n.string("showtimes.generalAdmission") }
        if section.available <= 0 { return L10n.string("showtimes.soldOut") }
        guard RemainingCount.isShown(section.available, capacity: section.total) else { return nil }
        return String(format: L10n.string("showtimes.sectionAvailable %lld %lld"), section.available, section.total)
    }

    private func sectionRowContent(_ section: SeatSection, interactive: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(section.name).font(SessionsTypography.rowTitleStrong)
                if let caption = sectionCaption(section) {
                    Text(caption)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer()
            if let label = section.priceLabel ?? section.priceCents.map(host.money) {
                Text(label).font(SessionsTypography.rowSubtitle)
            }
            if interactive, section.assigned {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .padding(.vertical, SessionsSpacing.sm)
        .opacity(section.assigned && section.available == 0 ? 0.5 : 1)
        .contentShape(Rectangle())
    }

    /// The party list under the map says whose each seat is; chips above it
    /// would list the same seats a second time. An addition to a booking
    /// (`picksMany`) leads with them too, so Update booking's map reads as a
    /// new booking's.
    private var showsSelectionBar: Bool {
        model.picksMany || (detail.requiresSeat && !model.showsPartyList)
    }

    /// The map's hairline (`SpotMapGround`) where its band meets the card.
    private var mapHairline: some View {
        Rectangle().fill(SpotMapGround.hairline(brand)).frame(height: 1)
    }

    @ViewBuilder
    private func seats(_ section: SeatSection?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsSelectionBar {
                SeatSelectionBar(model: model)
                    .padding(SessionsSpacing.md)
            }
            Group {
                if showsMap {
                    // One map from the kept read to the live seats: the room
                    // as the session page read it, still and quieted while
                    // this sheet's own seats come, then brought up in place —
                    // the same view, so its zoom and size never jump.
                    let quieted = model.seatsLoad != .loaded
                    SeatMapView(model: model)
                        // Lighter than disabled, so a short wait reads as
                        // waiting; still not tappable.
                        .opacity(quieted ? 0.6 : 1)
                        .allowsHitTesting(!quieted)
                        .accessibilityHidden(quieted)
                        .overlay {
                            if quieted {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .accessibilityElement()
                                    .accessibilityLabel(L10n.string("common.loading"))
                            }
                        }
                        // The dim fades off, never swaps; at once under
                        // Reduce Motion.
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: quieted)
                        .accessibilityFocused($mapFocused)
                } else {
                    switch model.seatsLoad {
                    case .loading:
                        // The seat map's own minimum footprint, so the legend
                        // doesn't jump when the map arrives.
                        SkeletonView(cornerRadius: \.card)
                            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: 160)
                            .accessibilityLabel(L10n.string("common.loading"))
                    case .failed:
                        // Never an empty room with nothing to pick: the seats
                        // didn't come, so say so and offer them again.
                        // Kept in place while Try again runs, its button spinning,
                        // so focus stays on what the buyer pressed.
                        SessionsErrorState(isRetrying: model.isRetryingSeats, retry: { Task { await model.retrySeats() } })
                            .frame(maxWidth: .infinity, minHeight: 160)
                    case .loaded:
                        // Drawn above, with the kept read's map.
                        EmptyView()
                    }
                }
            }
            .padding(SessionsSpacing.md)
            // The map's own ground (`SpotMapGround`) across the card, as
            // the web's picker bleeds its frame through a sheet: a band of
            // the wash with the map's hairline above and below it.
            .spotMapGroundBand(brand)
            .overlay(alignment: .top) {
                // Only under the selection bar: with nothing above it, the
                // band starts at the card's own edge.
                if showsSelectionBar { mapHairline }
            }
            .overlay(alignment: .bottom) { mapHairline }
            .sessionsAnimation(value: model.seatsLoad)
            // The error takes the skeleton's place inside the sheet, so
            // VoiceOver hears nothing unless it is told; Android's is a
            // polite live region.
            .onChange(of: model.seatsLoad) { previous, load in
                if load == .failed {
                    AccessibilityNotification.Announcement(SessionsErrorState.standardAnnouncement).post()
                } else if previous == .failed, load == .loaded {
                    // Try again drew the map: focus moves onto it.
                    mapFocused = true
                }
            }
            // A Try again that fails again leaves the state where it was, so
            // say so: the button stopped spinning and nothing else changed.
            .onChange(of: model.isRetryingSeats) { _, retrying in
                if !retrying, model.seatsLoad == .failed {
                    AccessibilityNotification.Announcement(SessionsErrorState.standardAnnouncement).post()
                }
            }
            // The key sits in the map's own bar (`SeatMapView`); under the
            // band, only what holds the button back.
            if (model.seatsStillNeeded > 0 && !model.heldSeatIds.isEmpty) || model.seatMessage != nil {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                if model.seatsStillNeeded > 0, !model.heldSeatIds.isEmpty {
                    // More tickets than seats: checkout seats every ticket, so
                    // say what holds the button back.
                    Text(L10n.string("showtimes.seatsToPick \(model.seatsStillNeeded)"))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let message = model.seatMessage {
                    SessionsInlineError(message)
                }
            }
            .padding(SessionsSpacing.md)
            }
        }
        .sessionsAnimation(value: model.seatMessage)
        // The map's wash runs edge to edge, inside the card's corners.
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
        .sessionsCardSurface(padding: 0)
    }
}

/// Above the map, as on the web: a chip for each picked seat in seat order
/// (its × lets that seat go), and Clear.
struct SeatSelectionBar: View {
    let model: SessionBookingModel

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let picked = model.pickedSeats.sorted { ($0.rowLabel, $0.x) < ($1.rowLabel, $1.x) }
        HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
            if picked.isEmpty {
                Text(L10n.string("showtimes.nothingPicked"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                Spacer(minLength: 0)
            } else {
                FlowLayout(spacing: SessionsSpacing.xs) {
                    ForEach(picked) { seat in
                        chip(seat)
                    }
                }
                Spacer(minLength: 0)
                Button(L10n.string("showtimes.clearSelection")) {
                    Task { await model.clearSeats() }
                }
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(brand.accentTextColor)
                .buttonStyle(.plain)
                .disabled(model.isHolding)
            }
        }
        .sessionsAnimation(value: picked.map(\.bareId))
    }

    private func chip(_ seat: Seat) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            Text(seat.label)
                .font(SessionsTypography.rowTitleStrong.monospacedDigit())
            Button {
                Task { await model.toggleSeat(seat) }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    // A tap target bigger than the glyph.
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.seatTapsBlocked)
            .accessibilityLabel(String(format: L10n.string("showtimes.remove %@"), seat.label))
        }
        .padding(.leading, SessionsSpacing.sm)
        .background(brand.accentColor.opacity(0.14), in: brand.radii.roundShape)
    }
}

/// The section's seats drawn at their coordinates, with the stage or screen.
/// Dense sections scroll sideways rather than shrinking seats past a tap target.
struct SeatMapView: View {
    let model: SessionBookingModel

    @Environment(\.brandTheme) private var brand
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var width: CGFloat = 320
    /// How far two fingers have drawn the map in: 1 is fitted.
    @State private var zoom: CGFloat = 1
    /// The stage's name measured as drawn, so the fit takes in the outline
    /// that grows round it.
    @State private var stageNameWidth: CGFloat = 0

    /// Big enough for the seat's number to read, small enough that a
    /// phone-width house of a dozen seats a row fits without scrolling.
    private let minimumSeat: CGFloat = 16

    /// What the seat colours mean, in the bar under the map beside the zoom.
    private var legend: some View {
        SeatLegend(
            showsWithheld: model.layout.contains { $0.state == .withheld },
            showsAccessible: model.layout.contains { $0.accessible && !$0.wheelchair && $0.kind != "companion" },
            showsWheelchair: model.layout.contains { $0.wheelchair },
            showsCompanion: model.layout.contains { $0.kind == "companion" },
            stage: model.seatStage
        )
    }

    /// Seats drawn a little fuller than the layout's spacing radius, as the
    /// web's dots nearly touch: the numbers get room without the house
    /// outgrowing the card.
    private var seatRadius: Double { model.layoutRadius * 1.15 }

    var body: some View {
        let geometry = layoutGeometry(zoom: zoom)
        // Runs out over the card's padding (`seats(_:)`) when zoomed.
        // The key shares the bar under the map with the zoom, so no seat
        // sits under the buttons.
        SpotMapZoomScroll(fittedHeight: layoutGeometry(zoom: 1).size.height, zoom: $zoom, bleed: SessionsSpacing.md, bleedTop: SessionsSpacing.md, legend: AnyView(legend)) {
            Canvas { context, _ in
                draw(in: &context, geometry: geometry)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                guard let seat = seat(at: location, geometry: geometry) else { return }
                Task { await model.toggleSeat(seat) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.string("showtimes.seatMap"))
            .accessibilityValue(SpotMapMarking.spokenNames(
                model.seatMarkings,
                stage: model.seatStage?.labelDisplay == "none" ? model.seatStage?.label : nil
            ))
            .accessibilityChildren {
                // Every seat, so a VoiceOver user finds the ones they can't
                // pick too, and hears why — as the web map reads them.
                ForEach(model.layout) { seat in
                    if seat.state == .available || seat.state == .selected {
                        Button(seatAccessibilityLabel(seat)) {
                            Task { await model.toggleSeat(seat) }
                        }
                        .accessibilityAddTraits(seat.state == .selected ? .isSelected : [])
                    } else {
                        Text(seatAccessibilityLabel(seat))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background {
            stageName?
                .fixedSize()
                .hidden()
                .accessibilityHidden(true)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stageNameWidth = $0 }
        }
        // Another section opens fitted, not zoomed into a corner of the last.
        .onChange(of: model.selectedSectionId) { zoom = 1 }
    }

    private struct Geometry {
        var origin: (x: Double, y: Double)
        var scale: Double
        var size: CGSize
        /// Drawn a quarter turned to fit (``SpotMapTurn``): a tall thin room
        /// across the phone instead of down it.
        var turned = false
    }

    /// The box the map is fitted to when deciding to turn it: the picker has
    /// no fixed height, so a room is weighed against a box a little wider
    /// than deep — a tall thin studio turns, a wide or square room doesn't.
    private static let boxAspect = 0.75

    /// The map fitted to the width, then drawn `zoom` times larger.
    ///
    /// Fitted to what the room draws — the spots' drawings, the row letters
    /// just past their leading ends, the stage with its name — with the rows
    /// in the middle of the card, so a reformer reads at a usable size on a
    /// phone. The letter's room is kept at both ends, so the rows stay
    /// centred under the stage.
    /// The letters and the stage's name are sized in points, so the fit
    /// takes them in at the scale it lands on.
    private func layoutGeometry(zoom: CGFloat) -> Geometry {
        guard let seatBounds = model.seatBounds else {
            return Geometry(origin: (0, 0), scale: 1, size: CGSize(width: width, height: 0))
        }
        let rows = rowsToLetter
        let box = CGSize(width: Double(width), height: Double(width) * Self.boxAspect)
        // The spots' own middle, which the card centres on.
        let spots = model.layout.reduce((min: Double.infinity, max: -Double.infinity)) { span, seat in
            let half = model.seatDrawnFootprint(seat)
            return (Swift.min(span.min, seat.x - half.x), Swift.max(span.max, seat.x + half.x))
        }
        let stageLabel = stageLabelWidth()
        func fitted(atScale guess: Double?) -> (bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double), turned: Bool, fit: Double) {
            var bounds = seatBounds
            if !rows.isEmpty {
                let letter = guess.map { Double(letterPoints(scale: $0)) / $0 } ?? seatRadius * SpotMapFit.rowLetterSeatShare
                let room = SpotMapFit.rowLetterRoom(letterSize: letter)
                for row in rows {
                    guard let first = row.first, let last = row.last else { continue }
                    bounds.minX = Swift.min(bounds.minX, first.x - model.seatDrawnFootprint(first).x - room)
                    bounds.maxX = Swift.max(bounds.maxX, last.x + model.seatDrawnFootprint(last).x + room)
                }
            }
            // A stage drawn round its name grows past its authored width.
            if let stage = model.seatStage, let stageLabel, let guess {
                let half = stageLabel / guess / 2
                bounds.minX = Swift.min(bounds.minX, stage.x - half)
                bounds.maxX = Swift.max(bounds.maxX, stage.x + half)
            }
            if spots.min < spots.max {
                let centred = SpotMapFit.centred(minX: bounds.minX, maxX: bounds.maxX, on: (spots.min + spots.max) / 2)
                bounds.minX = centred.minX
                bounds.maxX = centred.maxX
            }
            let turned = SpotMapTurn.decide(
                content: CGSize(width: bounds.maxX - bounds.minX, height: bounds.maxY - bounds.minY),
                box: box
            )
            if turned {
                bounds = (minX: bounds.minY, minY: -bounds.maxX, maxX: bounds.maxY, maxY: -bounds.minX)
            }
            return (bounds, turned, Double(width) / max(bounds.maxX - bounds.minX, 1))
        }
        // Each pass reserves the letters and the stage's name at the last
        // pass's scale, which the reservation then shrinks: passes until it
        // holds still, so the name is reserved at the scale it is drawn at.
        var pass = fitted(atScale: nil)
        for _ in 0..<16 {
            let next = fitted(atScale: pass.fit)
            let settled = abs(next.fit - pass.fit) <= pass.fit * 0.0005
            pass = next
            if settled { break }
        }
        let (bounds, turned, fit) = pass
        let extentX = max(bounds.maxX - bounds.minX, 1)
        let extentY = max(bounds.maxY - bounds.minY, 1)
        // A drawn seat (a reformer, a bike) keeps its whole drawing in the
        // fit; only a seat that would shrink under a tap target scrolls.
        let legible = Double(minimumSeat) / max(model.seatMinimumSize, seatRadius * 2)
        let scale = max(fit, legible) * Double(zoom)
        return Geometry(
            origin: (bounds.minX, bounds.minY),
            scale: scale,
            size: CGSize(width: max(Double(width), extentX * scale), height: extentY * scale),
            turned: turned
        )
    }

    /// A row letter's size in points at `scale`: `SpotMapFit`'s rule,
    /// shared with Android and the web.
    private func letterPoints(scale: Double) -> CGFloat {
        CGFloat(SpotMapFit.rowLetterSize(seatRadius: seatRadius * scale))
    }

    /// The stage's name as the map draws it: in the outline when the stage
    /// has no mark.
    private var stageName: Text? {
        guard let stage = model.seatStage, stage.labelDisplay != "none", stage.mark == nil else { return nil }
        let label = stage.label ?? (stage.isScreen ? L10n.string("showtimes.screen") : L10n.string("showtimes.stage"))
        return Text(label.uppercased()).font(SessionsTypography.caption.weight(.bold)).tracking(1.5)
    }

    /// How wide, in points, a stage drawn round its name is: `nil` for a
    /// stage that shows a mark or only an edge, which keep their own width.
    private func stageLabelWidth() -> Double? {
        guard stageName != nil, stageNameWidth > 0 else { return nil }
        return Double(stageNameWidth) + Double(SessionsSpacing.md) * 2
    }

    /// Where an authored map point draws: turned first when the map is.
    private func point(_ x: Double, _ y: Double, _ geometry: Geometry) -> CGPoint {
        place(geometry.turned ? SpotMapTurn.point(x, y) : CGPoint(x: x, y: y), geometry)
    }

    /// Where a point already on the drawn layout lands in the canvas.
    private func place(_ at: CGPoint, _ geometry: Geometry) -> CGPoint {
        CGPoint(x: (at.x - geometry.origin.x) * geometry.scale, y: (at.y - geometry.origin.y) * geometry.scale)
    }

    /// The extra rotation everything drawn takes on the turned layout.
    private func turn(_ geometry: Geometry) -> Double { geometry.turned ? SpotMapTurn.degrees : 0 }

    private func draw(in context: inout GraphicsContext, geometry: Geometry) {
        let palette = SeatPalette(brand)
        for authored in model.seatMarkings {
            let marking = geometry.turned ? authored.quarterTurned() : authored
            SpotMapDrawing.drawMarking(marking, at: place(CGPoint(x: marking.x, y: marking.y), geometry), scale: geometry.scale, in: &context, brand: brand)
        }
        if let stage = model.seatStage, stage.labelDisplay == "none" {
            // The condensed stage: just its edge, with nothing to key in the legend.
            SpotMapDrawing.drawStageEdge(
                at: point(stage.x, stage.y, geometry), width: stage.width * geometry.scale, depth: stage.depth * geometry.scale,
                rotation: stage.rotation + turn(geometry), in: &context, brand: brand
            )
        } else if let stage = model.seatStage {
            let center = point(stage.x, stage.y, geometry)
            // Turned, the stage's long side runs down the map's left.
            let across = (geometry.turned ? stage.depth : stage.width) * geometry.scale
            let down = (geometry.turned ? stage.width : stage.depth) * geometry.scale
            var rect = CGRect(
                x: center.x - across / 2,
                y: center.y - down / 2,
                width: max(across, geometry.turned ? 10 : 0),
                height: max(down, geometry.turned ? 0 : 10)
            )
            let label = stage.label ?? (stage.isScreen ? L10n.string("showtimes.screen") : L10n.string("showtimes.stage"))
            let name = context.resolve(
                Text(label.uppercased()).font(SessionsTypography.caption.weight(.bold)).tracking(1.5).foregroundStyle(palette.ink.opacity(0.62))
            )
            if stage.mark == nil {
                // The outline holds its name: a short stage grows round the
                // word rather than the word running out past both its ends.
                let fits = name.measure(in: CGSize(width: CGFloat.infinity, height: .infinity))
                let width = max(rect.width, fits.width + SessionsSpacing.md * 2)
                let height = max(rect.height, fits.height + SessionsSpacing.xs * 2)
                rect = CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
            }
            let shape = Path(roundedRect: rect, cornerRadius: brand.radii.nested.sm)
            context.fill(shape, with: .color(palette.ink.opacity(0.14)))
            context.stroke(shape, with: .color(palette.ink.opacity(0.45)), lineWidth: 1)
            if let mark = stage.mark {
                // The mark stands in for the name, which the legend carries
                // in full — a small studio stage read "IN…" as text.
                SpotMapDrawing.drawStageMark(mark, label: label, labelDisplay: stage.labelDisplay, in: rect, scale: geometry.scale, context: &context, brand: brand)
            } else {
                context.draw(name, at: CGPoint(x: rect.midX, y: rect.midY))
            }
        }
        // Each seat in its block's own drawing, coloured as the web map
        // colours it — the same drawing the staff app's map uses. A seat
        // whose block isn't known keeps the picker's own spacing.
        let fallback = model.layoutRadius * 2 / SpotIconDrawing.fill
        for seat in model.layout {
            let spot = SpotMapSpot(
                id: seat.id.rawValue,
                label: seat.label,
                number: seat.number,
                x: seat.x,
                y: seat.y,
                rotation: seat.rotation + turn(geometry),
                icon: seat.icon,
                cellWidth: seat.cell?.width ?? fallback,
                cellDepth: seat.cell?.depth ?? fallback,
                wheelchair: seat.wheelchair,
                accessible: seat.accessible,
                companion: seat.kind == "companion",
                state: Self.spotState(seat.state)
            )
            SpotMapDrawing.draw(spot, at: point(seat.x, seat.y, geometry), scale: geometry.scale, zoom: Double(zoom), in: &context, brand: brand)
            // Not for sale: a disc keeps its faint ring so it reads apart from
            // a taken seat; a drawn seat is told apart by its fainter fill
            // alone, as on the web map.
            if seat.state == .withheld, seat.icon == nil {
                let radius = seatRadius * geometry.scale
                let center = point(seat.x, seat.y, geometry)
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(palette.withheldRing), lineWidth: 1)
            }
        }
        drawRowLetters(in: &context, geometry: geometry, color: palette.ink.opacity(SpotMapFit.rowLetterInkOpacity))
    }

    private static func spotState(_ state: Seat.State) -> SpotMapSpot.State {
        switch state {
        case .available: .available
        case .selected: .selected
        case .owned: .owned
        case .unavailable: .unavailable
        case .withheld: .withheld
        }
    }

    /// Each row's letter once, at its leading end (its top, on a map turned
    /// so the rows run down it), a little past its outer seat and in line
    /// with the row, so a curved row's letter follows its curve.
    private func drawRowLetters(in context: inout GraphicsContext, geometry: Geometry, color: Color) {
        let size = letterPoints(scale: geometry.scale)
        let font = Font.system(size: size, weight: .medium)
        for row in rowsToLetter {
            guard let first = row.first, let last = row.last else { continue }
            let a = point(first.x, first.y, geometry)
            let b = point(last.x, last.y, geometry)
            // The end that leads: the reading side across, the top down.
            let across = abs(b.x - a.x) >= abs(b.y - a.y)
            let aLeads = across ? (layoutDirection == .rightToLeft ? a.x > b.x : a.x < b.x) : a.y < b.y
            let (lead, lagging, leadSeat) = aLeads ? (a, b, first) : (b, a, last)
            let length = hypot(lead.x - lagging.x, lead.y - lagging.y)
            // Outward from the row, past its leading seat.
            let outward = length > 0
                ? CGVector(dx: (lead.x - lagging.x) / length, dy: (lead.y - lagging.y) / length)
                : CGVector(dx: layoutDirection == .rightToLeft ? 1 : -1, dy: 0)
            // Just past the spot's drawn edge, so the letter reads as its
            // row's name rather than floating a spot's pitch away.
            let text = context.resolve(Text(first.rowLabel).font(font).foregroundStyle(color))
            let gap = SpotMapFit.rowLetterOffset(drawnHalfAlong: drawnHalf(leadSeat, along: outward, geometry), letterSize: Double(size))
            context.draw(text, at: CGPoint(x: lead.x + outward.dx * gap, y: lead.y + outward.dy * gap))
        }
    }

    /// Half `seat`'s drawing along `along` on the canvas, in points.
    private func drawnHalf(_ seat: Seat, along: CGVector, _ geometry: Geometry) -> Double {
        let footprint = model.seatDrawnFootprint(seat)
        let half = geometry.turned ? (x: footprint.y, y: footprint.x) : footprint
        return (half.x * abs(along.dx) + half.y * abs(along.dy)) * geometry.scale
    }

    /// The rows that say their name at their ends, each in order across: only a
    /// lettered row, as on the web. A studio's blocks all number their row "1",
    /// which names nothing.
    private var rowsToLetter: [[Seat]] {
        var order: [String] = []
        var rows: [String: [Seat]] = [:]
        for seat in model.layout where seat.rowLabel.contains(where: \.isLetter) {
            let key = "\(seat.sectionId)\u{0}\(seat.rowLabel)"
            if rows[key] == nil { order.append(key) }
            rows[key, default: []].append(seat)
        }
        return order.compactMap { key in
            guard let row = rows[key], row.count > 1 else { return nil }
            return row.sorted { $0.x < $1.x }
        }
    }

    private func seat(at location: CGPoint, geometry: Geometry) -> Seat? {
        let radius = model.layoutRadius * geometry.scale
        var best: (Seat, CGFloat)?
        for seat in model.layout where seat.state == .available || seat.state == .selected {
            let center = point(seat.x, seat.y, geometry)
            let distance = hypot(center.x - location.x, center.y - location.y)
            // Anywhere on its drawing counts, a little past its edge: a
            // reformer is far longer than the gap to its neighbour.
            let footprint = model.seatFootprint(seat)
            let half = geometry.turned ? (x: footprint.y, y: footprint.x) : (x: footprint.x, y: footprint.y)
            let onDrawing = abs(center.x - location.x) <= half.x * geometry.scale + 4
                && abs(center.y - location.y) <= half.y * geometry.scale + 4
            if onDrawing || distance <= max(radius * 1.25, 14), distance < (best?.1 ?? .infinity) {
                best = (seat, distance)
            }
        }
        return best?.0
    }
}

/// The map's chrome colours, as the web's `SpotMapView` mixes them: its ink
/// for the stage, row letters and a not-for-sale disc's ring. The seats
/// themselves take `SpotMapDrawing`'s colours.
struct SeatPalette {
    let accent: Color
    let onAccent: Color
    let surface: Color
    let text: Color
    /// The accent a quarter of the way into the text: lines and labels.
    let ink: Color

    init(_ brand: BrandTheme) {
        accent = brand.accentColor
        onAccent = brand.accentOnColor
        surface = brand.surfacePrimaryBackground
        text = brand.surfacePrimaryText
        ink = text.mix(with: accent, by: 0.25)
    }

    /// The faint ring a not-for-sale disc keeps.
    var withheldRing: Color { ink.opacity(0.3) }
}

/// What the seat colours mean, drawn with the map's own fills. "Not for sale",
/// "Accessible" and "Wheelchair space" join only when the map has such a
/// place, as on the web.
struct SeatLegend: View {
    var showsWithheld = false
    /// A step-free seat: a seat with the solid access badge on its corner.
    var showsAccessible = false
    /// A wheelchair space: a square-ish space with the wheelchair inside.
    var showsWheelchair = false
    /// A companion seat: a seat with the outlined person badge.
    var showsCompanion = false
    /// A stage drawn as a mark is keyed first, with its name.
    var stage: SeatMapStage?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        // One line while it fits; on a narrow phone (or in French) "Not for
        // sale" takes a line of its own rather than truncating. Past that —
        // a stage keyed by name beside the colours, in French — the keys wrap
        // wherever the line runs out: never a row wider than the bar, which
        // pushed the whole booking card off the sides of the sheet.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SessionsSpacing.lg) {
                common
                withheld
                access
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                HStack(spacing: SessionsSpacing.lg) { common }
                HStack(spacing: SessionsSpacing.lg) {
                    withheld
                    access
                }
            }
            FlowLayout(spacing: SessionsSpacing.lg, lineSpacing: SessionsSpacing.xs) {
                common
                withheld
                access
            }
        }
        .font(SessionsTypography.caption)
        .foregroundStyle(Color.sessionsSubduedText)
    }

    @ViewBuilder
    private var common: some View {
        if let stage, stage.mark != nil, let mark = StageIconView(icon: stage.icon) {
            item(stage.label ?? (stage.isScreen ? L10n.string("showtimes.screen") : L10n.string("showtimes.stage"))) { mark }
        }
        // The map's own state colours, so the key matches the seats.
        item(L10n.string("showtimes.legend.available")) { StateSwatch(state: .available) }
        item(L10n.string("showtimes.legend.selected")) { StateSwatch(state: .selected) }
        item(L10n.string("showtimes.legend.taken")) { StateSwatch(state: .unavailable) }
    }

    @ViewBuilder
    private var withheld: some View {
        if showsWithheld {
            let palette = SeatPalette(brand)
            item(L10n.string("showtimes.legend.withheld")) {
                Circle().fill(SpotMapDrawing.colors(.withheld, brand: brand).body).overlay { Circle().stroke(palette.withheldRing, lineWidth: 1) }
            }
        }
    }

    /// The access keys, on a line of their own when the row runs out, as
    /// "Not for sale" does. Each is the place as the map draws it — drawn by
    /// the map's own `SpotMapDrawing` — a size up from the colour keys so its
    /// mark reads.
    @ViewBuilder
    private var access: some View {
        if showsAccessible {
            item(L10n.string("showtimes.legend.accessible"), size: Self.accessSwatch) { AccessSwatch(kind: .accessible) }
        }
        if showsWheelchair {
            item(L10n.string("showtimes.legend.wheelchair"), size: Self.accessSwatch) { AccessSwatch(kind: .wheelchair) }
        }
        if showsCompanion {
            item(L10n.string("showtimes.legend.companion"), size: Self.accessSwatch) { AccessSwatch(kind: .companion) }
        }
    }

    private static let accessSwatch: CGFloat = 18

    private func item(_ label: String, size: CGFloat = 14, @ViewBuilder swatch: () -> some View) -> some View {
        HStack(spacing: SessionsSpacing.xs) {
            swatch().frame(width: size, height: size)
            // Whole on one line: short of room the key takes a second row
            // (``ViewThatFits`` above), never "Sélection-/née".
            Text(label)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// One state's key, in the two fills a place is drawn with on the map
/// (``SpotMapDrawing/colors(_:brand:)``): the body inside, its frame as a
/// ring round it — so a free reformer's beige frame reads as the free key's,
/// not a dark dot. A hairline of the map's ink outside keeps each one's edge
/// on the map bar's tint in light and dark, where a taken place's fills sit
/// close to the bar's own.
private struct StateSwatch: View {
    let state: SpotMapSpot.State

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let fills = SpotMapDrawing.colors(state, brand: brand)
        Circle()
            .fill(fills.body)
            .overlay { Circle().strokeBorder(fills.detail, lineWidth: 2.5) }
            .overlay { Circle().strokeBorder(SpotMapDrawing.ink(brand).opacity(0.35), lineWidth: 0.75) }
    }
}

/// One access key: a free place drawn by the map's own renderer, so the
/// legend can't drift from the map. A seat sits low and left in the box so
/// the badge on its corner fits inside it; a space fills it.
private struct AccessSwatch: View {
    enum Kind { case accessible, wheelchair, companion }
    let kind: Kind

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            // A seat's badge reaches 0.6 of its radius past the seat's
            // corner at a swatch's size (well under the badge's cap, so
            // ``SpotMapDrawing/accessBadge(room:zoom:)`` still straddles it), so
            // the seat takes the box less that overhang.
            let overhang = kind == .wheelchair ? 0 : SpotMapDrawing.badgeShare * 0.6
            let seat = side / (1 + overhang)
            let center = CGPoint(x: seat / 2, y: side - seat / 2)
            let spot = SpotMapSpot(
                id: "", label: "", number: "", x: 0, y: 0, rotation: 0, icon: nil,
                cellWidth: 1, cellDepth: 1, wheelchair: kind == .wheelchair,
                accessible: kind == .accessible, companion: kind == .companion, state: .available
            )
            // The Available key's faint ring, under the badge, so the place
            // holds its edge on a dark card.
            let box = CGRect(x: center.x - seat / 2, y: center.y - seat / 2, width: seat, height: seat).insetBy(dx: 0.5, dy: 0.5)
            let outline = kind == .wheelchair
                ? Path(roundedRect: box, cornerRadius: seat * SpotMapDrawing.wheelchairCornerShare)
                : Path(ellipseIn: box)
            var ringed = context
            ringed.fill(outline, with: .color(SpotMapDrawing.colors(.available, brand: brand).body))
            ringed.stroke(outline, with: .color(SpotMapDrawing.ink(brand).opacity(0.4)), lineWidth: 1)
            SpotMapDrawing.draw(spot, at: center, scale: seat / SpotIconDrawing.fill, in: &context, brand: brand)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Place holds

/// The hold, leading the bar's quiet line under the class: a pie that drains
/// across it and the time left, "◔ 6 min · 3 spots", in caution with seconds
/// for the last minute. One line with an icon, never a row of its own, so a
/// hold makes the bar no taller than "3 spots" does. VoiceOver reads the
/// fixed time it is held until instead of a ticking one. Once the hold is
/// lost it stays, crossfading to an empty ring and "Hold ended", so the bar
/// changes height once — as the banner opens above Pay — not twice.
struct PlaceHoldBadge: View {
    let placeHold: PlaceHoldModel
    let lost: Bool

    /// Whether there is anything to show: a hold counting down, or one lost.
    static func shows(_ placeHold: PlaceHoldModel, lost: Bool) -> Bool {
        placeHold.notice != nil || lost
    }

    var body: some View {
        // Both share one place, so the countdown fades out over the ended
        // one fading in, on the same beat as the banner and the button.
        ZStack(alignment: .leading) {
            badge
                .transition(.opacity)
        }
        .sessionsAnimation(value: lost)
    }

    @ViewBuilder private var badge: some View {
        if let notice = placeHold.notice {
            HStack(spacing: SessionsSpacing.xs) {
                // About 120 steps across the hold, and every second in the
                // last minute; never frame by frame.
                TimelineView(.periodic(from: .now, by: notice.urgent ? 1 : max(1, notice.window / 120))) { context in
                    PlaceHoldRing(left: notice.left(at: context.date), urgent: notice.urgent)
                }
                .frame(width: 12, height: 12)
                Text(notice.time)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(notice.urgent ? Color.sessionsWarningText : Color.sessionsSubduedText)
            .sessionsAnimation(value: notice.urgent)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(notice.accessibleText)
        } else if lost {
            HStack(spacing: SessionsSpacing.xs) {
                PlaceHoldRing(left: 0, urgent: false)
                    .frame(width: 12, height: 12)
                Text(L10n.string("placeHold.holdEnded"))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.sessionsSubduedText)
        }
    }
}

/// What is left of the hold: a ring with a pie inside that empties clockwise
/// from the top the way a kitchen timer runs down — a pie, not an arc, so it
/// never reads as a loading spinner beside Pay. In the last minute the ring
/// goes to full strength.
struct PlaceHoldRing: View {
    let left: Double
    let urgent: Bool

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
            // The outline is quieter than the pie until the last minute.
            var outline = context
            outline.opacity = urgent ? 1 : 0.55
            outline.stroke(Path(ellipseIn: rect), with: .foreground, style: StrokeStyle(lineWidth: 1.5))
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = rect.width / 2 - 2.25
            guard left > 0, radius > 0 else { return }
            var pie = Path()
            pie.move(to: center)
            // What is left runs from where the emptied part ends round to 12.
            pie.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(-90 + (1 - left) * 360),
                endAngle: .degrees(270),
                clockwise: false
            )
            pie.closeSubpath()
            context.fill(pie, with: .foreground)
        }
        .accessibilityHidden(true)
    }
}

/// A caution or critical card: what happened, what it means, and the way on.
struct PlaceHoldBanner: View {
    let heading: String
    let detail: String?
    var critical = false
    var action: (label: String, perform: () -> Void)?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            Image(systemName: critical ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(critical ? brand.criticalColor : Color.sessionsWarningText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(heading)
                    .font(SessionsTypography.rowTitleStrong)
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let action {
                    Button(action.label, action: action.perform)
                        .buttonStyle(.sessions(.secondary))
                        .padding(.top, SessionsSpacing.sm)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .accessibilityElement(children: .contain)
        .transition(.sessionsCollapse)
    }
}

/// Continue was refused: fewer places are left than the buyer asked for.
/// Said where they choose the quantity, with the way forward — the order
/// lowered to what is left, or how many to take off, or that held tickets
/// often come back.
struct PlaceHoldRefusal: View {
    let model: SessionBookingModel
    let detail: BookableSession
    let left: Int

    static let anchor = "placeHoldRefusal"

    var body: some View {
        PlaceHoldBanner(heading: content.heading, detail: content.body)
            // Continue answered with this, not with the checkout: say it, and
            // again whenever what it says changes.
            .onChange(of: "\(content.heading). \(content.body)", initial: true) { _, said in
                AccessibilityNotification.Announcement(said).post()
            }
    }

    private var content: (heading: String, body: String) {
        let places = model.placeHold.places
        if left > 0 {
            // Places, not ticket picks: a class's party counts its people.
            let over = model.placesCount - left
            return (
                String(format: L10n.string("placeHold.onlyLeft %@"), places(left)),
                model.placesAdjusted || over <= 0
                    ? L10n.string("placeHold.adjusted")
                    : String(format: L10n.string("placeHold.removeToContinue %@"), places(over))
            )
        }
        return detail.soldOut
            ? (L10n.string("placeHold.soldOut"), L10n.string("placeHold.soldOutBody"))
            : (L10n.string("placeHold.noneLeft"), L10n.string("placeHold.noneLeftBody"))
    }
}

/// The hold ran out while the buyer was still checking out, and how that was
/// settled: gone to somebody else (with the way back), or left for Pay to
/// re-check. A renewal is good news the countdown already shows.
struct PlaceHoldEnded: View {
    let placeHold: PlaceHoldModel
    let ending: PlaceHoldEnding
    /// Critical only when nothing on the checkout can be completed; sold out
    /// with a waitlist to join instead is a way on, in the caution tone.
    var critical: Bool? = nil
    let changeOrder: (() -> Void)?

    var body: some View {
        PlaceHoldBanner(
            heading: placeHold.endingMessage(ending),
            detail: placeHold.endingDetail(ending),
            critical: critical ?? placeHold.lost,
            action: changeOrder.map { (L10n.string("placeHold.goBack"), $0) }
        )
    }
}

// MARK: - Checkout

/// Pay, stacked over the "Your booking" sheet when the booking had choices
/// to make there: what is being bought, how to pay and the priced order,
/// then buy. Closes on its own once the booking completes — the outcome
/// belongs to the sheet beneath, which it reveals as it leaves.
struct SessionCheckoutSheet: View {
    @Bindable var model: SessionBookingModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand

    var body: some View {
        NavigationStack {
            form
                .brandedSheetSurface(brand)
                .navigationTitle(L10n.string("session.checkoutHeading"))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    // The step names itself; what it books goes under it.
                    if let detail = model.detail {
                        ToolbarItem(placement: .principal) {
                            CheckoutHeading(model: model, detail: detail)
                        }
                    }
                    if model.phase == .choosing {
                        SessionsCloseToolbarItem()
                    }
                }
        }
        .interactiveDismissDisabled(model.phase == .submitting)
        .task { model.schedulePreview() }
        .onChange(of: model.showsOutcome) { _, shows in
            guard shows else { return }
            // Pay has played its check here; the outcome beneath takes the
            // sheet in this same turn, in another hosting controller, and
            // assembles as this one leaves.
            Task {
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(32))
                dismiss()
            }
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // A ticket order's summary is its ticket types, so where and
                // what stay up here; a class's summary line says them. Not
                // when: the subheading already says the day and the start,
                // as on the web and Android.
                if let detail = model.detail, !detail.ticketTypes.isEmpty || detail.saysTicketsForPlaces {
                    SessionsCard {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            if let line = orderLine(detail) {
                                Label(line, systemImage: "ticket")
                            }
                            // A class booked for the buyer and their guests.
                            if !detail.isTicketed, model.placesCount > 1 {
                                Label(L10n.string("manage.people \(model.placesCount)"), systemImage: "person.2")
                            }
                            if let seats = seatsLabel(model.heldSeatLabels, spots: model.detail?.saysTicketsForPlaces != true) {
                                Label(seats, systemImage: "chair")
                            }
                            if let location = detail.locationName {
                                Label(location, systemImage: "mappin.and.ellipse")
                            }
                        }
                        .font(SessionsTypography.rowSubtitle)
                    }
                    .opacity(model.holdLost ? 0.4 : 1)
                }

                // How to pay; the sheet's heading says Test mode, once.
                CheckoutPaymentFields(model: model, testTagOnHeading: true)

                // The order summary, line by line down to what is due, right
                // above Pay: the sheet shows it whole, so the class isn't
                // named twice over Pay. The subheading names the class, so
                // its line is the bill's quiet first row; what pays reads
                // first.
                if !model.joinsWaitlist, let detail = model.detail {
                    // "Amount due" only when money is: a bill a pass settles
                    // ends on the pass's own line.
                    BookingPaymentSummary(model: model, detail: detail, showsTotal: model.amountDue > 0, quietItems: true, showsHeldSeats: true)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(L10n.string("booking.orderSummary"))
                }
            }
            .padding(.horizontal)
            // Room between the heading and how to pay.
            .padding(.top, SessionsSpacing.lg)
            .padding(.bottom)
            .dismissesKeyboardOnTap()
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        // As tall as Pay with, the summary and the pay bar, as the web and
        // Android size it, rather than a full-height sheet with an empty
        // middle; a card's fields or a long order grows it to the top.
        .sheetFitsContent()
        // Pay alone in the bar, saying the amount: no header and no
        // summary to grow into, the order summary stands above it. The bar
        // still runs the progress line along its top while the booking is
        // made.
        .sessionsSummaryTray(
            isPresented: .constant(false),
            isEnabled: false,
            isBusy: model.showsCheckoutProgress,
            trayLabel: nil
        ) {
            EmptyView()
        } bar: {
            CheckoutPayBar(
                model: model,
                close: { dismiss() },
                changeOrder: {
                    model.changeOrder()
                    dismiss()
                },
                showsSummary: false
            )
        }
    }

    private func orderLine(_ detail: BookableSession) -> String? {
        // A seated class: "3 spots" for its party, the seats on the line below.
        guard !detail.ticketTypes.isEmpty else { return detail.isTicketed ? detail.placeCountLabel(model.placesCount) : nil }
        return model.tickets.types.compactMap { type in
            let quantity = model.tickets.quantity(type)
            guard quantity > 0 else { return nil }
            // A rate sold in sets has a number in its own name: "4 × Group of
            // 4" reads as sixteen.
            return type.soldInSets
                ? L10n.format("booking.ticketSetLine %lld %@", quantity, type.name)
                : L10n.format("booking.ticketLine %lld %@", quantity, type.name)
        }
        .joined(separator: ", ")
    }
}

/// The checkout's heading in its bar: "Payment", with the flask Test tag
/// straight after it when the business takes test payments — the whole
/// checkout is a test, so the ways to pay don't say it again — and under it
/// what is being booked on one line, with a held place's ring and minutes
/// beside it (the summary row that carried the hold is gone from the bar).
private struct CheckoutHeading: View {
    let model: SessionBookingModel
    let detail: BookableSession

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: SessionsSpacing.xs + 2) {
                Text(L10n.string("session.checkoutHeading"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if model.isTestMode {
                    TestModeTag()
                }
            }
            HStack(spacing: SessionsSpacing.xs) {
                // The class gives way first; the day and start stay whole.
                BookingOneLineText(detail: detail)
                if PlaceHoldBadge.shows(model.placeHold, lost: model.holdLost) {
                    Text(verbatim: "·")
                        .accessibilityHidden(true)
                    PlaceHoldBadge(placeHold: model.placeHold, lost: model.holdLost)
                        .fixedSize()
                }
            }
            .font(SessionsTypography.caption)
            .foregroundStyle(Color.sessionsSubduedText)
        }
        .accessibilityElement(children: .contain)
    }
}

/// How to pay: a guest buyer's own details, a pass or the card, codes and the
/// add-ons — and how a hold ended, when it ended without being lost. Drawn on
/// the stacked checkout, or on the "Your booking" sheet itself when the
/// booking has nothing to choose.
struct CheckoutPaymentFields: View {
    @Bindable var model: SessionBookingModel
    /// The sheet's heading says Test mode for the whole checkout, so the
    /// Payment section doesn't say it again.
    var testTagOnHeading = false

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var addingCode: CheckoutCodeKind?

    /// What a way to pay opens when picked (the card's form in its row),
    /// scrolled into view rather than left under the bar.
    private static let openedChoice = "payment.openedChoice"

    var body: some View {
        ScrollViewReader { proxy in
        fields
            .onChange(of: paymentChoice.wrappedValue) { _, choice in
                guard choice == .card, chargesCard else { return }
                // Once it has opened: the row grows on the reveal curve.
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    withAnimation(SessionsMotion.reveal) { proxy.scrollTo(Self.openedChoice) }
                }
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            // A hold that ended without being lost (renewals spent, or sold
            // out with a waitlist to join instead) says so here; a lost one
            // says so above Pay.
            if let ending = model.placeHold.ending, ending != .renewed, !model.holdLost {
                PlaceHoldEnded(placeHold: model.placeHold, ending: ending, critical: false, changeOrder: nil)
            }

            if model.checksOutAsGuest, let guest = model.guest {
                GuestBuyerForm(guest: guest)
                    .onChange(of: guest.email) { model.schedulePreview() }
            }

            // The web's Payment section: how Pay pays, and in test mode the
            // test card it pays with.
            // A membership on hold on this day brings the list too, beside
            // the card it leaves the buyer with, so they see why it isn't
            // paying.
            if !model.creditOptions.isEmpty || !model.buyablePasses.isEmpty || model.offeredGiftCard != nil || !heldMembershipRows.isEmpty {
                CheckoutPaymentSection(
                    testMode: model.isTestMode,
                    testCard: $model.testCard,
                    cardSelected: chargesCard,
                    cardFormInOptions: true,
                    showsTestTag: !testTagOnHeading
                ) {
                    // The web's payment option list: one radio list, the
                    // method as the card it is, its name over what it holds.
                    // What the buyer already holds leads, in the server's
                    // order, then buying a pass, then the card — as on the
                    // web and Android.
                    PaymentOptionList(rows: paymentRows, selection: paymentChoice) { choice in
                        switch choice {
                        case .card:
                            // The card's form inside its row, once chosen,
                            // then the codes: they only ever take money off
                            // what the card pays, so they leave with it when
                            // a pass or credit is chosen.
                            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                                // A gift card code paying it all leaves the
                                // card nothing to charge: no card form, as a
                                // free order has none, only the codes.
                                if !model.giftCardPaysInFull {
                                    CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                                }
                                if showsCodes { codes }
                            }
                            .id(Self.openedChoice)
                        case .buyPass:
                            // The passes to choose from, then the card the
                            // pass is paid with: the web's `BuyPassDetails`.
                            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                                BuyPassChoices(model: model)
                                if chargesCard {
                                    CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                                }
                            }
                        case .giftCard:
                            // Short of the order (a party it doesn't cover),
                            // the card form for the rest sits under it.
                            if model.giftCardRemainder > 0 {
                                CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                            }
                        case .credit, .held:
                            EmptyView()
                        }
                    }
                }
                // Held still while the booking is made: as the buyer saw it,
                // not faded, just not tappable — only Pay spins.
                .allowsHitTesting(model.phase != .submitting)
            } else if chargesCard {
                CheckoutPaymentSection(
                    testMode: model.isTestMode,
                    testCard: $model.testCard,
                    // A gift card code paying it all leaves the card nothing
                    // to charge: only the codes stay in its row.
                    showsCardForm: !model.giftCardPaysInFull,
                    cardExtra: showsCodes ? AnyView(codes) : nil,
                    showsTestTag: !testTagOnHeading
                )
                .disabled(model.phase == .submitting)
                .transition(.sessionsCollapse)
            }

            // Add-ons: the tip and the donation, one section, shown while
            // either part is.
            let showsTip = model.detail?.acceptsTips == true && model.paysByCard && model.subtotal > 0 && !model.joinsWaitlist
            if showsTip || model.showsDonation, let detail = model.detail {
                SessionsFormSection(L10n.string("booking.addOns")) {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        if showsTip {
                            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                                Text(L10n.string("booking.tip")).font(SessionsTypography.rowTitle)
                                Picker(L10n.string("booking.tip"), selection: $model.tipPercent) {
                                    Text(L10n.string("booking.noTip")).tag(0)
                                    ForEach([15, 18, 20], id: \.self) { Text("\($0)%").tag($0) }
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                        if model.showsDonation {
                            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                                Text(L10n.string("booking.donation")).font(SessionsTypography.rowTitle)
                                if let message = detail.donationMessage {
                                    DonationMessageText(markdown: message)
                                } else {
                                    Text(L10n.format("booking.donationCause %@", detail.businessName))
                                        .font(SessionsTypography.rowSubtitle)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                                TextField(L10n.string("booking.donationAmount"), text: $model.donationText, prompt: Text(verbatim: host.money(0)))
                                    #if os(iOS)
                                    .keyboardType(.decimalPad)
                                    #endif
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 180, alignment: .leading)
                            }
                        }
                    }
                }
            }

            if let error = model.error {
                SessionsInlineError(error)
            }
        }
        .sessionsAnimation(value: model.error)
        .sessionsAnimation(value: model.placeHold.ending)
        .sessionsAnimation(value: model.buyPassId)
        // Lost under the buyer: the fields stay where they were —
        // collapsing them would shrink the sheet under their thumb — faded
        // and inert.
        .disabled(model.holdLost)
        .opacity(model.holdLost ? 0.4 : 1)
        .sessionsAnimation(value: model.holdLost)
    }

    /// The codes ride only a card checkout for the session itself, as the
    /// tip and the donation do.
    private var showsCodes: Bool {
        model.paysByCard && model.subtotal > 0 && !model.joinsWaitlist
    }

    /// The discount and gift-card codes, last in the card's row: a pill for
    /// each kind, opening its own sheet, and a row for each applied one.
    private var codes: some View {
        CheckoutCodesEntry(
            offered: model.detail?.offeredCodes ?? CheckoutCodeKind.allCases,
            applied: appliedCodes,
            isDisabled: model.isApplyingCode,
            isAdding: addingCode != nil,
            add: { addingCode = $0 },
            remove: { kind in
                switch kind {
                case .discount: model.removeDiscountCode()
                case .giftCard: model.removeGiftCardCode()
                }
            }
        )
        .sheet(item: $addingCode) { kind in
            switch kind {
            case .discount:
                CheckoutCodeSheet(
                    kind: .discount,
                    text: $model.discountCode,
                    error: model.discountCodeError,
                    isApplying: model.isApplyingCode
                ) {
                    await model.applyDiscountCode()
                    return model.appliedDiscountCode != nil
                }
            case .giftCard:
                CheckoutCodeSheet(
                    kind: .giftCard,
                    text: $model.giftCardCode,
                    error: model.giftCardCodeError,
                    isApplying: model.isApplyingCode,
                    issuer: model.detail.map {
                        ProductCardIssuer(name: $0.businessName, iconURL: host.absolute($0.businessIconURL))
                    }
                ) {
                    await model.applyGiftCardCode()
                    return model.appliedGiftCardCode != nil
                }
            }
        }
    }

    private var appliedCodes: [AppliedCheckoutCode] {
        var codes: [AppliedCheckoutCode] = []
        if let code = model.appliedDiscountCode {
            codes.append(AppliedCheckoutCode(kind: .discount, code: code, amount: model.appliedDiscountAmount.map(host.money)))
        }
        if let code = model.appliedGiftCardCode {
            codes.append(AppliedCheckoutCode(kind: .giftCard, code: code, amount: model.appliedGiftCardAmount.map(host.money)))
        }
        return codes
    }
}

/// One way to pay for a session: the card, a pass or membership the buyer
/// holds, or a pass bought with the booking. Which pass is the carousel's
/// choice inside that row, so moving it never re-creates the row.
enum PaymentChoice: Hashable {
    case card
    case credit(ID)
    /// A gift card the buyer holds here, spent by its code.
    case giftCard
    case buyPass
    /// A membership on hold on the session's day: a row, never a choice.
    case held(ID)
}

extension CheckoutPaymentFields {
    /// Pay charges a card: for the session itself, or for a priced pass
    /// bought with it. A waitlist join charges nothing.
    var chargesCard: Bool {
        guard !model.joinsWaitlist else { return false }
        if let pass = model.buyingPass { return pass.effectivePrice > 0 }
        if model.spendingGiftCard != nil { return model.giftCardRemainder > 0 }
        return model.paysByCard && model.subtotal > 0
    }

    /// The model's two selections as the one choice the list draws.
    var paymentChoice: Binding<PaymentChoice> {
        Binding(
            get: {
                if model.buyingPass != nil { return .buyPass }
                if let id = model.creditId { return .credit(id) }
                if model.spendingGiftCard != nil { return .giftCard }
                return .card
            },
            set: { choice in
                switch choice {
                case .card:
                    model.buyPassId = nil
                    model.creditId = nil
                    model.giftCardId = nil
                case .credit(let id):
                    model.creditId = id
                case .giftCard:
                    model.giftCardId = model.offeredGiftCard?.id
                case .buyPass:
                    model.chooseBuyPass()
                case .held:
                    break
                }
            }
        )
    }

    /// A membership here on hold on this day, as a row that can't be chosen
    /// saying so ("On hold until Dec 19"), leading the list where the member
    /// would look for it — the web's `heldMembershipItems`
    /// (`SessionBookingModel.shownHeldMemberships`).
    var heldMembershipRows: [PaymentOptionRow<PaymentChoice>] {
        guard let detail = model.detail else { return [] }
        return model.shownHeldMemberships.map { held in
            PaymentOptionRow(
                value: .held(held.id),
                method: .pass(businessName: detail.businessName, iconURL: detail.businessIconURL, membership: true),
                primary: held.name,
                secondary: held.holdLine(timeZone: detail.timeZone),
                disabled: true
            )
        }
    }

    /// The list's rows: each pass or membership the buyer holds, "Buy a
    /// pass" while the business sells one that covers the party, then the
    /// card. "Buy a pass" wears the chosen pass as its small card, the way
    /// the product checkout draws a pass being bought.
    var paymentRows: [PaymentOptionRow<PaymentChoice>] {
        let iconURL = model.detail?.businessIconURL
        var rows = heldMembershipRows
        rows += model.creditOptions.map { option in
            PaymentOptionRow(
                value: PaymentChoice.credit(option.id),
                method: .pass(businessName: model.detail?.businessName ?? option.name, iconURL: iconURL, membership: option.kind == .membership),
                primary: option.name,
                secondary: creditBalance(option, units: model.placesCount)
            )
        }
        // A gift card held here, after the passes and memberships and before
        // buying a pass, as the server orders them. Its last four only.
        if model.offeredGiftCard != nil {
            rows.append(PaymentOptionRow(
                value: .giftCard,
                method: .giftCard(businessName: model.detail?.businessName ?? "", iconURL: iconURL),
                primary: L10n.string("checkout.giftCard"),
                secondary: model.giftCardDetail(money: host.money)
            ))
        }
        if let shown = model.buyingPass ?? model.buyablePasses.first {
            rows.append(PaymentOptionRow(
                value: .buyPass,
                method: .pass(
                    businessName: model.detail?.businessName ?? shown.name,
                    iconURL: iconURL,
                    artURL: shown.imageURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
                ),
                primary: L10n.string("booking.buyPass"),
                secondary: L10n.string("booking.buyPass.hint")
            ))
        }
        rows.append(PaymentOptionRow(value: .card, method: .card(brand: model.isTestMode ? model.testCard.brand : nil), primary: L10n.string("payment.card")))
        return rows
    }
}

/// What "Buy a pass" opens: the passes the session's checkout sells to book
/// it with, each drawn as the product card the shop and its sheet draw
/// (``ProductOfferCard``), its price under it, intro offers and the best
/// value tagged as on the web. Picking one makes Pay buy it, then book this
/// session with it. The row it opens from already says what it is, so it has
/// no heading.
struct BuyPassChoices: View {
    let model: SessionBookingModel

    @Environment(VerticalsHost.self) private var host
    /// Which edges have cards past them, for the fade that says the row
    /// scrolls: the trailing one from the start, the leading one once moved.
    @State private var hidden = ScrollEdges(leading: false, trailing: true)

    var body: some View {
        let passes = model.buyablePasses
        let bestValue = BuyablePass.bestValueId(in: passes)
        let seller = ProductSeller(
            name: model.detail?.businessName ?? "",
            timeZone: model.detail?.timeZone ?? .current,
            iconURL: model.detail?.businessIconURL
        )
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: SessionsSpacing.md) {
                ForEach(passes, id: \.id) { pass in
                    BuyPassCard(
                        pass: pass,
                        seller: seller,
                        bestValue: pass.id == bestValue,
                        selected: model.buyPassId == pass.id
                    ) {
                        model.buyPassId = pass.id
                    }
                }
            }
            .scrollTargetLayout()
            // Room for the chosen card's ring and tick, which draw outside it.
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
        }
        .scrollTargetBehavior(.viewAligned)
        .onScrollGeometryChange(for: ScrollEdges.self) { geometry in
            ScrollEdges(
                leading: geometry.contentOffset.x > 1,
                trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1
            )
        } action: { _, edges in
            hidden = edges
        }
        // The cards fade out at an edge with more past it — a mask on the
        // cards themselves, so it reads the same in light and dark and over
        // the chosen card's ring.
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(hidden.leading ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fade)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(hidden.trailing ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.fade)
            }
            .animation(.easeOut(duration: 0.2), value: hidden)
        }
        .padding(.horizontal, -8)
        .padding(.vertical, -8)
    }

    /// How far the fade at a scrolling edge reaches.
    static let fade: CGFloat = 28
}

/// Which ends of a horizontal row have content scrolled past them.
struct ScrollEdges: Equatable {
    var leading: Bool
    var trailing: Bool
}

/// One pass to buy: the product card the shop draws for it, ringed and
/// ticked once chosen, with its price under it — the tag that sets it apart
/// ("Intro offer", "Best value") over the price, and what each class comes
/// to beside it.
struct BuyPassCard: View {
    let pass: BuyablePass
    let seller: ProductSeller
    let bestValue: Bool
    let selected: Bool
    let action: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary

    /// The card's width: a pass and a peek of the next.
    static let width: CGFloat = 208

    private var tag: String? {
        pass.introOffer ? L10n.string("products.introOffer") : bestValue ? L10n.string("products.bestValue") : nil
    }

    var body: some View {
        // The card's own corner, so the ring follows it.
        let radius = min(brand.radii.lg, Self.width / 100 * 6.5)
        Button(action: action) {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                ProductOfferCard(product: pass.offer, seller: seller)
                    .frame(width: Self.width)
                    .background {
                        RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                            .strokeBorder(brand.accentColor, lineWidth: 2)
                            .padding(-4)
                            .opacity(selected ? 1 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        // On the foot's corner, clear of the kind on the
                        // stub's head.
                        BuyPassCheckBadge(selected: true)
                            .offset(x: 8, y: 8)
                            .opacity(selected ? 1 : 0)
                            .scaleEffect(selected ? 1 : 0.6)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    // Every card keeps the tag's line, so the prices line
                    // up across the row.
                    HStack(spacing: 5) {
                        Circle().fill(brand.accentColor).frame(width: 6, height: 6)
                        Text((tag ?? " ").uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .lineLimit(1)
                    }
                    .foregroundStyle(brand.accentTextColor)
                    .opacity(tag == nil ? 0 : 1)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(host.moneyOrFree(pass.effectivePrice))
                            .font(SessionsTypography.rowTitleStrong)
                            .monospacedDigit()
                        if pass.effectivePrice < pass.price {
                            Text(host.money(pass.price))
                                .font(SessionsTypography.caption)
                                .strikethrough()
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                        if let each = pass.perSessionPrice {
                            Text(vocabulary.productPerSessionPrice(host.money(each)))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(brand.surfacePrimaryText)
                }
                .padding(.horizontal, 2)
            }
            .frame(width: Self.width, alignment: .leading)
            .contentShape(Rectangle())
            .sessionsAnimation(value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([tag, pass.name, pass.summary(vocabulary, timeZone: seller.timeZone), host.moneyOrFree(pass.effectivePrice)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

extension BuyablePass {
    /// The pass as the shop's product, for its product card.
    var offer: ProductOffer {
        ProductOffer(
            id: id,
            kind: .pass,
            name: name,
            description: nil,
            imageURL: imageURL,
            price: price,
            effectivePrice: effectivePrice,
            sessionCount: sessionCount,
            billingCycle: nil,
            expiresAfter: expiration?.after,
            sessionsAccumulate: false,
            soldOut: false,
            fulfillmentInstructions: nil,
            purchaseBlocks: [],
            stripePublishableKey: stripePublishableKey ?? "",
            expiresAt: expiration?.at?.date,
            introOffer: introOffer
        )
    }
}

/// The selected mark on a "Buy a pass" card, as on the web's pass cards: a
/// solid accent disc with the on-accent tick when chosen, an empty ring
/// otherwise.
private struct BuyPassCheckBadge: View {
    let selected: Bool

    @Environment(\.brandTheme) private var brand

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: brand.radii.round, style: .circular)
        ZStack {
            if selected {
                shape.fill(brand.accentColor)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(brand.accentOnColor)
            } else {
                shape.strokeBorder(brand.surfacePrimaryBorder, lineWidth: 1.5)
            }
        }
        .frame(width: 24, height: 24)
        .overlay(shape.strokeBorder(brand.surfacePrimaryBackground, lineWidth: 2).padding(-2))
        .accessibilityHidden(true)
    }
}

/// The priced order and Pay, pinned under whichever sheet holds the
/// payment, with the hold's countdown leading the summary's quiet line.
struct CheckoutPayBar: View {
    @Bindable var model: SessionBookingModel
    /// A lost hold's Close.
    let close: () -> Void
    /// A lost hold's "Change your order": back to the choices.
    let changeOrder: () -> Void
    /// The header over Pay that grows the bar into the order summary. Off on the
    /// checkout sheet, whose order summary stands whole right above Pay and
    /// whose subheading carries the hold.
    var showsSummary = true

    @Environment(VerticalsHost.self) private var host
    @Environment(\.scenePhase) private var scenePhase
    /// VoiceOver's place, moved to Pay — or what Pay became — when the hold
    /// ends, so a buyer who was in a field or on Pay doesn't start again from
    /// the top.
    @AccessibilityFocusState private var payFocused: Bool

    var body: some View {
        Group {
            if showsSummary || model.joinsWaitlist {
                summaryBar
            } else {
                SessionsActionBar(showsHairline: !model.showsCheckoutProgress) { actionContent }
            }
        }
        // A refusal is said in the sheet under the order summary: put it
        // away so the buyer reads it.
        .onChange(of: model.error) { _, error in
            if error != nil { model.showsOrderSummary = false }
        }
        // Said once each — the last minute, how the hold ended — never the
        // ticking time.
        // `initial`: a checkout opened inside the last minute says so too.
        // Always said: VoiceOver may already be on Pay when it turns, and
        // moving focus to where it is says nothing; the button's hint keeps
        // the reason for whoever comes back to it.
        .onChange(of: model.placeHold.announcement, initial: true) { _, announcement in
            guard let announcement else { return }
            AccessibilityNotification.Announcement(announcement).post()
        }
        // Only a lost hold pulls VoiceOver's place to the button: any other
        // ending leaves the buyer where they are.
        .onChange(of: model.holdLost) { _, lost in
            if lost { payFocused = true }
        }
        // A suspended app's timers don't run: re-read the clock on return.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.placeHold.tick() }
        }
    }

    private var summaryBar: some View {
        // No hairline while the order summary stands on the bar (the two are
        // one surface), or while the progress line takes the bar's top edge.
        // Nothing else runs along that edge: the hold's countdown is the
        // ring in the summary's quiet line, so the bar sits still until
        // something is in flight.
        let showsHold = PlaceHoldBadge.shows(model.placeHold, lost: model.holdLost)
        return SessionsActionBar(showsHairline: !model.showsCheckoutProgress && !model.showsOrderSummary) {
            if model.joinsWaitlist {
                Text(L10n.string("session.waitlist.noCharge"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsHold {
                    PlaceHoldBadge(placeHold: model.placeHold, lost: model.holdLost)
                        .font(SessionsTypography.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // What is being booked, over a quiet line; a tap grows the
                // bar into the order summary, the name crossing over into
                // "Summary". Pay says the amount, so the bar never does.
                SessionsSummaryToggle(
                    // Free tickets, booked right here with no checkout to
                    // stack: their bands, "2× Regular", as Continue's bar
                    // names them.
                    namesTicketBands ? ticketBandSummary(model.tickets) ?? barTitle : barTitle,
                    detail: namesTicketBands ? nil : barDetail,
                    isPresented: $model.showsOrderSummary,
                    accessibilityHint: L10n.string("booking.orderSummary.hint"),
                    // The hold leads that quiet line, "◔ 6 min · 3 spots",
                    // and moves up after "Summary" as the bar grows.
                    detailAccessory: showsHold ? PlaceHoldBadge(placeHold: model.placeHold, lost: model.holdLost) : nil
                )
            }
        } action: {
            actionContent
        }
    }

    /// What the bar names: the pass bought with the booking, which the
    /// amount pays for, else the class — as every client's bar says it.
    private var barTitle: String {
        model.buyingPass?.name ?? model.detail?.title ?? L10n.string("booking.total")
    }

    /// The one quiet line under it, only when it says something the title
    /// doesn't: how many places, past one ("3 spots") — after the class
    /// when a pass bought with it leads the bar ("Barre · 3 spots").
    private var barDetail: String? {
        let places = model.placesCount > 1 ? model.barCount : nil
        guard model.buyingPass != nil else { return places }
        let parts = [model.detail?.title, places].compactMap { $0?.nilIfBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Pay, with what a lost hold or the door's age rule says above it.
    private var actionContent: some View {
            VStack(spacing: SessionsSpacing.md) {
                // A lost hold opens here, above the button it turned: what
                // happened, then the way on, where the buyer's thumb already
                // is.
                if model.holdLost, let ending = model.placeHold.ending {
                    PlaceHoldBanner(
                        heading: model.placeHold.endingMessage(ending),
                        detail: model.placeHold.endingDetail(ending),
                        critical: true
                    )
                    // Fades in as its row opens, together with Pay turning
                    // and the summary line crossfading.
                    .transition(.opacity)
                }
                // The door age rule, in its own row directly above Pay: Pay
                // stays enabled, and tapping it unticked marks the row.
                if let prompt = model.ageRulePrompt, let label = model.ageRuleLabel, !model.holdLost {
                    AdmissionAgeCheckbox(
                        prompt: prompt,
                        label: label,
                        isOn: $model.ageRuleAccepted,
                        invalid: model.ageRuleInvalid
                    )
                    .disabled(model.phase == .submitting)
                    .transition(.sessionsCollapse)
                }
                payButton
            }
            .sessionsAnimation(value: model.holdLost)
            .sessionsAnimation(value: model.ageRuleLabel)
    }

    /// Pay, and what it turns into when the hold is lost: the same button,
    /// so VoiceOver's place stays on it. Close and Change your order step
    /// back, so they settle to a secondary button; Join waitlist (a sold-out
    /// session that takes one) is still a step forward and stays primary.
    private var payButton: some View {
        let lostAction = model.lostHoldAction
        let ending = model.placeHold.ending.flatMap { $0 == .renewed ? nil : $0 }
        return Button {
            switch lostAction {
            case .changeOrder:
                changeOrder()
            case .close:
                close()
            case nil:
                // The order summary stays up while the booking is made, its
                // progress line running along its top: what is being paid
                // for stays in view through Stripe's sheet and the charge.
                Task { await model.submit() }
            }
        } label: {
            // "Pay | $16.95", "Book | 1 credit": the button is where the
            // checkout says what it charges, open or closed.
            if lostAction == nil {
                let label = model.payButtonLabel(money: host.money)
                SessionsAmountButtonLabel(verb: label.verb, amount: label.amount, spokenLabel: label.spoken)
                    .contentTransition(.opacity)
            } else {
                Text(payLabel(lostAction))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
        }
        // Still spinning once on the waitlist, for the beat before the sheet
        // leaves: never back to "Book" under what it just did. Booked, the
        // check disc stands in its place. Drawn from the kept answer, it
        // spins until the fresh read lands rather than sitting dead and grey.
        .buttonStyle(.sessions(
            lostAction == nil ? .primary : .secondary,
            isLoading: model.phase == .submitting || model.phase.isWaitlisted || (lostAction == nil && !model.loadedFresh)
        ))
        .disabled(lostAction == nil && !model.canSubmit)
        // Booked: the button it was becomes the check disc, with its burst
        // and a tap of the phone, before the booked page takes the sheet.
        .opacity(model.phase == .booked ? 0 : 1)
        .overlay {
            if model.phase == .booked {
                BookingSuccessDisc()
            }
        }
        .accessibilityFocused($payFocused)
        // Why the button now says what it does.
        .accessibilityHint(ending.map { ending in
            [model.placeHold.endingMessage(ending), model.placeHold.endingDetail(ending)]
                .compactMap { $0 }
                .joined(separator: ". ")
        } ?? "")
        .sessionsAnimation(value: lostAction)
    }

    /// Free tickets booked on "Your booking": the bar names what was picked,
    /// as Continue's would have. A paid checkout keeps the class's name.
    private var namesTicketBands: Bool {
        guard let detail = model.detail else { return false }
        return detail.isFree && !detail.ticketTypes.isEmpty
    }

    private func payLabel(_ lostAction: SessionBookingModel.LostHoldAction?) -> String {
        switch lostAction {
        case .changeOrder: return L10n.string("placeHold.goBack")
        case .close: return L10n.string("common.close")
        case nil:
            return model.joinsWaitlist
                ? L10n.string("session.waitlist.join")
                // Free, booked right here: "Get tickets" for a performance's
                // ticket types, else "Book", as the web's booking sheet says it.
                : model.detail?.isFree == true
                    ? L10n.string(model.detail?.freeBookingSaysGetTickets == true ? "showtimes.getTickets" : "booking.book")
                // A seated class books; only a performance buys tickets.
                : model.detail?.saysTicketsForPlaces == true ? L10n.string("showtimes.buy") : L10n.string("booking.book")
        }
    }

    private func totalRow(_ label: String, _ amount: Int, isTotal: Bool = false) -> some View {
        SessionsSummaryRow(
            label,
            value: amount < 0 ? "−\(host.money(-amount))" : host.moneyOrFree(amount),
            emphasis: isTotal ? .total : .adjustment
        )
    }
}

/// Booked, or on the waitlist: the "Your booking" sheet's last word, with
/// the way to the calendar and Done.
struct BookingOutcomeView: View {
    let model: SessionBookingModel
    /// Sizes the sheet to the confirmation; off when the page is pushed.
    var fitsSheet: Bool = false
    let done: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.brandTheme) private var brand
    /// The whole room, opened from the booked map's close-up.
    @State private var showsWholeMap = false
    /// The page arrives piece by piece (``BookingLanding``): only the first
    /// time it is drawn for this booking, never on a redraw or a reload.
    @State private var assembles: Bool
    /// "Remind me before class", while the app can still ask; on, once the
    /// buyer allowed it here; nil once they declined, or with nothing to ask.
    @State private var reminder: ReminderStep?

    init(model: SessionBookingModel, fitsSheet: Bool = false, done: @escaping () -> Void) {
        self.model = model
        self.fitsSheet = fitsSheet
        self.done = done
        _assembles = State(initialValue: !model.outcomeAssembled && model.phase == .booked)
    }

    var body: some View {
        Group {
            if case .waitlisted(let position) = model.phase {
                waitlisted(position: position)
            } else {
                confirmation
                    .environment(\.bookingAssemblyPlays, assembles)
                    .onAppear { model.outcomeAssembled = true }
                    // Asked of the app once, as the page arrives: the step
                    // drops in with the rest — Turn on while the system can
                    // still ask, "Reminders on" when the app already may —
                    // so a buyer who allowed notifications earlier is told
                    // they'll be reminded rather than shown nothing.
                    .task {
                        guard reminder == nil, let step = ReminderStep(await host.pushReminderStatus()) else { return }
                        withAnimation(SessionsMotion.animation(SessionsMotion.reveal, reduceMotion: reduceMotion)) { reminder = step }
                    }
            }
        }
        .toolbar {
            if doneOverPhoto {
                // The checkmark on its own dark disc, not the bar's glass:
                // glass takes on the colour under it, so over a red-lit room
                // Done was a red pill on a red photo.
                ToolbarItem(placement: Self.overPhotoPlacement) {
                    Button(action: done) {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.55), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("common.done"))
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                SessionsConfirmToolbarItem(.done, action: done)
            }
        }
    }

    /// Done sits on the class's photo: the confirmation's hero has an image.
    /// There the accent pill can melt into a photo in the brand's own colour
    /// (a deep red-lit room), so Done takes a dark capsule with a white
    /// label, over a scrim that darkens the photo's top edge, rather than the
    /// tinted pill.
    private var doneOverPhoto: Bool {
        if case .waitlisted = model.phase { return false }
        return model.detail.flatMap(heroURL) != nil
    }

    private static var overPhotoPlacement: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    /// The activity's cover, resolved on the app's origin.
    private func heroURL(_ detail: BookableSession) -> URL? {
        detail.heroImageURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
    }

    /// The class name, when it is, and "Booked", on the cover — the web's
    /// booked-sheet header.
    private func hero(_ detail: BookableSession) -> some View {
        SheetHero(url: heroURL(detail), height: 200, topScrim: true) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(detail.title)
                    .font(SessionsTypography.heroTitle)
                    .foregroundStyle(brand.surfacePrimaryText)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                    Text(detail.eventDateLine ?? BookingTimeline.longDateTime(detail.startAt, timeZone: detail.timeZone))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(brand.surfacePrimaryText)
                    StatusBadge.booked(L10n.string("schedule.status.booked"))
                }
            }
            .padding(.horizontal)
            .padding(.bottom, SessionsSpacing.sm)
            .accessibilityElement(children: .combine)
        }
    }

    /// The party's faces, the viewer first, at most three and then "+N" —
    /// the web's booked card — on the hero's trailing edge, clear of the words.
    private func partyFaces(_ detail: BookableSession) -> some View {
        let guests = model.party.guests.map { $0.name.nilIfBlank }
        let viewer: (name: String?, url: URL?) = (detail.viewerName ?? model.viewerNameSeen, detail.viewerAvatarURL ?? model.viewerAvatarSeen)
        // The viewer leads, as on the session page — beside a guest they
        // booked too, when they hold a place of their own.
        let people: [(name: String?, url: URL?)] = model.attendee == .myself
            ? [viewer] + guests.map { ($0, nil) }
            : (detail.bookedAdmissions != nil ? [viewer] : []) + [(model.guestName.nilIfBlank, nil)] + guests.map { ($0, nil) }
        let shown = people.prefix(3)
        // Faces the height of the line beside them (24pt), so who is coming
        // reads as one line under the head rather than a row of its own.
        return HStack(spacing: -8) {
            ForEach(Array(shown.enumerated()), id: \.offset) { index, person in
                Avatar(name: person.name, url: person.url, size: 24)
                    .overlay(Circle().stroke(brand.surfacePrimaryBackground, lineWidth: 2))
                    .zIndex(Double(shown.count - index))
            }
            if people.count > shown.count {
                Text(verbatim: "+\(people.count - shown.count)")
                    .font(SessionsTypography.captionSmall.weight(.semibold))
                    .padding(.leading, 14)
            }
        }
        .accessibilityHidden(true)
    }

    /// "About this class", who runs it and for how long, back to the session.
    @ViewBuilder
    private func about(_ detail: BookableSession) -> some View {
        let line = BookingTimeline.aboutLine(
            instructorName: detail.instructor?.name,
            minutes: BookingTimeline.durationMinutes(startAt: detail.startAt, endAt: detail.endAt)
        )
        if detail.instructor != nil || line != nil {
            BookingAboutRow(
                title: L10n.string(detail.saysTicketsForPlaces ? "booking.booked.aboutEvent" : "booking.booked.aboutClass"),
                instructor: detail.instructor,
                line: line,
                action: done
            )
        }
    }

    /// The web's booked sheet, left-aligned: "You're in!" as the first, done
    /// step of the timeline, with what paid and the party under it, the
    /// confirmation code on its own chip, then what happens next — the
    /// confirmation going out, free cancellation closing, the check-in —
    /// then About this class and Add to calendar — under the class's cover.
    /// Done is in the bar, and the sheet is the confirmation's own height.
    private var confirmation: some View {
        let detail = model.detail
        let rows = detail.map {
            BookingTimeline.rows(
                justBooked: true,
                // A show is entered on its tickets, whatever it sells; a class is checked in to.
                ticketed: $0.saysTickets,
                freeCancellationUntil: $0.freeCancellationUntil,
                startAt: $0.startAt,
                placeName: $0.locationName,
                timeZone: $0.timeZone,
                // The sheet has no ··· menu to cancel from; the session
                // page's booked card does, and says so.
                cancelsFromMenu: false,
                reminder: reminder,
                testBooking: $0.testBooking
            )
        } ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let detail {
                    // The booking's summary, become the page's cover: it
                    // settles into place first.
                    hero(detail)
                        .bookingAssemblyStep(0, settles: true)
                }
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    // The room with only the party's spots lit, their faces on
                    // them, and the party's faces and places on the corner
                    // away from them: drawn from the booking itself, so it is
                    // there from the moment the booking lands.
                    // A close-up of the party's corner of the room, as the
                    // session page's booked map draws it; a tap opens the
                    // whole room.
                    if showsMap, let room = model.justBookedRoom {
                        room.preview
                            .closeUp(opening: { showsWholeMap = true }, label: L10n.string("bookedMap.openWholeMap"))
                            .sheet(isPresented: $showsWholeMap) {
                                BookedWholeMapSheet(room: room)
                            }
                            .bookingAssemblyStep(1)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        BookingTimelineStep(systemImage: "checkmark", emphasized: true, continues: !rows.isEmpty || !guests.isEmpty) {
                            VStack(alignment: .leading, spacing: 2) {
                                // The head leads the timeline: a larger check
                                // and title, the title's first line centred on
                                // the check; the ⋯ keeps its 44pt target
                                // centred on that line without making it taller.
                                HStack(alignment: .top, spacing: SessionsSpacing.xs) {
                                    Text(title)
                                        .font(SessionsTypography.sectionTitle)
                                        .accessibilityAddTraits(.isHeader)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    // What to do with the booking — Add to
                                    // calendar — under ⋯, as on the session
                                    // page's booked card.
                                    if let detail, detail.calendarURL != nil || detail.googleCalendarURL != nil {
                                        Menu {
                                            AddToCalendarMenuItems(calendarURL: detail.calendarURL, googleCalendarURL: detail.googleCalendarURL)
                                        } label: {
                                            Image(systemName: "ellipsis.circle")
                                                .font(.title3)
                                                .foregroundStyle(Color.sessionsSubduedText)
                                                .frame(minWidth: 44, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .accessibilityLabel(L10n.string("bookingCard.actions"))
                                        .timelineHeadingAccessory()
                                    }
                                }
                                // Booked only for guests, who and what paid are
                                // the "Added" step's rows, under this one.
                                if guests.isEmpty {
                                    // The party's faces, the viewer first, beside who and where.
                                    HStack(spacing: SessionsSpacing.sm) {
                                        if !showsMap, let detail { partyFaces(detail) }
                                        // Who and where, a subdued line under the
                                        // news, as the session page's steps say it.
                                        if let party = partyLine {
                                            Text(party)
                                                .font(SessionsTypography.rowSubtitle)
                                                .foregroundStyle(Color.sessionsSubduedText)
                                        }
                                    }
                                    // What paid and the code, on the payment card the
                                    // session page's booked step draws: one marker for
                                    // the viewer's own booking and a guest's.
                                    if !model.bookedPaymentChipLines.isEmpty || model.confirmationCode != nil {
                                        BookedPaymentChip(
                                            lines: model.bookedPaymentChipLines,
                                            code: model.confirmationCode,
                                            receiptLink: model.bookedReceiptLink
                                        )
                                        .padding(.top, SessionsSpacing.md)
                                        .transition(.opacity)
                                    }
                                }
                            }
                        }
                        .lead()
                        .bookingAssemblyStep(1)
                        // Booked only for others: their places as the session
                        // page's "Added" step, a row each with its payment card.
                        if !guests.isEmpty {
                            BookedGuestsStep(guests: guests, continues: !rows.isEmpty, saysSeats: detail?.saysTicketsForPlaces ?? false)
                                .bookingAssemblyStep(2)
                        }
                        // The check-in step carries the guests' codes when
                        // the viewer holds none of their own. Under the
                        // filled check, the door rings in the accent, as on
                        // the session page and the web: one filled marker,
                        // the news.
                        BookingTimelineView(rows: rows, place: detail.flatMap { detail in
                            detail.locationName.map {
                                SessionPlace(name: $0, address: detail.locationAddress, latitude: detail.locationLatitude, longitude: detail.locationLongitude)
                            }
                        }, ringsCheckIn: true, checkInCode: model.bookedGuestCheckIn, tickets: model.bookedTickets, pendingTickets: model.bookedTickets != nil && (detail?.isPerformance == true || detail?.ticketTypes.isEmpty == false) ? model.bookedAdmissions : 0, turnOnReminders: turnOnReminders, assemblyOrder: guests.isEmpty ? 2 : 3)
                    }
                    .sessionsAnimation(value: reminder)
                    // A guest's Sessions account, offered once they've
                    // booked: under what happens next, as on the web.
                    if let offer = model.guestAccountOffer {
                        GuestAccountOfferCard(offer: offer)
                            .bookingAssemblyStep(rows.count + 3)
                    }
                    if let detail {
                        about(detail)
                            .bookingAssemblyStep(rows.count + 4)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .sessionsAnimation(value: model.confirmationCode)
                .sessionsAnimation(value: model.guestAccountOffer?.isVisible)
            }
        }
        // The cover runs up under the bar and its Done.
        .ignoresSafeArea(.container, edges: .top)
        .sheetFitsContent(fitsSheet)
        // The guests' code sheet, opened from the check-in step.
        .bookingManagementSheets(model.bookedGuestCheckIn)
        // The tickets sheet, opened from a ticket's stub.
        .bookingManagementSheets(model.bookedTickets)
        // The stub's Spot map: the whole room this sheet already draws.
        .onChange(of: model.bookedGuestCheckIn?.showsSpotMap == true) { _, shows in
            guard shows else { return }
            model.bookedGuestCheckIn?.showsSpotMap = false
            if showsMap { showsWholeMap = true }
        }
    }

    /// The places booked only for others, from the checkout's answer.
    private var guests: [BookedGuest] { model.bookedGuests }

    /// Turn on: the system's own prompt, and only now. Allowed, the step
    /// becomes a done one; declined, it goes.
    private var turnOnReminders: () -> Void {
        {
            Task {
                let answer = await host.requestPushReminders()
                withAnimation(SessionsMotion.reveal) {
                    switch answer {
                    case .granted: reminder = .on
                    case .declined: reminder = nil
                    case .notDetermined: break
                    }
                }
            }
        }
    }

    /// The booking has spots on a map: the map card leads.
    private var showsMap: Bool {
        !model.layout.isEmpty && !model.bookedSeatLabels.isEmpty
    }

    /// A performance keeps its own words; a place booked for a guest is
    /// theirs ("Sam is in!"); everything else is the web's "You're in!".
    private var title: String {
        if model.detail?.saysTickets == true {
            return L10n.string("showtimes.booked.title")
        }
        // Who it was booked for: the session rereads once booked, and the
        // options can move on under the confirmation.
        if (model.bookedAttendee ?? model.attendee) == .guest, let name = model.guestName.nilIfBlank {
            return L10n.format("booking.booked.inTitleForGuest %@", name)
        }
        return L10n.string("booking.booked.inTitle")
    }

    /// Who is coming and where: "2 tickets · Seats A1 and A2" for a ticket
    /// order, "2 people · Spot 3" for a class booked for a party, "Spot 3"
    /// for one seated place; nil for one unseated place.
    private var partyLine: String? {
        guard let detail = model.detail else { return nil }
        let seats = seatsLabel(model.bookedSeatLabels, spots: !detail.saysTicketsForPlaces)
        let line: [String?]
        if detail.saysTicketsForPlaces {
            line = [detail.placeCountLabel(model.bookedAdmissions), seats]
        } else {
            line = [model.bookedAdmissions > 1 ? L10n.string("manage.people \(model.bookedAdmissions)") : nil, seats]
        }
        // A place booked for someone else says whose guest it is, as the
        // session page's guest step does: "Your guest · Spot 6".
        let guest = model.bookedAttendee == .guest ? L10n.string("booking.booked.yourGuest") : nil
        let parts = ([guest] + line).compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func waitlisted(position: Int?) -> some View {
        VStack(spacing: SessionsSpacing.lg) {
            Spacer()
            Image(systemName: "hourglass.circle.fill")
                .font(SessionsTypography.heroSymbol)
                .imageScale(.large)
                .foregroundStyle(brand.accentTextColor)
            Text(L10n.string("session.waitlist.joined"))
                .font(SessionsTypography.sectionTitle)
            if let position {
                Text(String(format: L10n.string("session.waitlist.position %lld"), position))
                    .font(SessionsTypography.rowTitleStrong)
            }
            if let detail = model.detail {
                Text(detail.waitlistAutomatic
                    ? L10n.string("session.waitlist.joined.automatic")
                    : L10n.string("session.waitlist.joined.hint"))
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .multilineTextAlignment(.center)
            }
            // A guest's Sessions account, to manage the waitlist place.
            if let offer = model.guestAccountOffer {
                GuestAccountOfferCard(offer: offer)
                    .padding(.top, SessionsSpacing.sm)
            }
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sessionsAnimation(value: model.guestAccountOffer?.isVisible)
    }
}

/// "Who's coming", a row each: the buyer's own place, then every guest — each
/// with their spot on the map in a column of its own (so the numbers line up
/// down the list, an empty dashed pill where one is still needed). The list
/// sits under the map it reads from, so it has no heading of its own; the
/// name is for VoiceOver. A guest's row is spot | their Name and Email card |
/// ×, the pill and × on the card's first line: the name field says who they
/// are. The first row is the You / Guest switch, with the card under it when
/// it's a guest. A tap on the map fills the first row without a seat; a tap on
/// a row's seat lets it go, so the next tap is that row's. The web's
/// `PartyList`.
struct BookingPartyList: View {
    @Bindable var model: SessionBookingModel
    let detail: BookableSession

    @Environment(\.brandTheme) private var brand
    @Environment(VerticalsHost.self) private var host
    /// The fields the buyer has left, by field id: a missing or mistyped
    /// value says so only then, so a row just added isn't scolded.
    @State private var left: Set<String> = []
    /// The field card's first line, for the pill and × beside it.
    @ScaledMetric(relativeTo: .body) private var cardFirstLine: CGFloat = 46
    #if os(iOS)
    /// A phone's width stacks a guest's card under their row's header.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var stacksGuestCard: Bool { horizontalSizeClass == .compact }
    #else
    private var stacksGuestCard: Bool { false }
    #endif
    /// The guest just taken off, for a few seconds' Undo, with the name
    /// their row had ("Guest 1") for the message.
    @State private var removed: RemovedRow?

    struct RemovedRow: Equatable {
        let guest: RemovedPartyGuest
        let title: String
        var id: String { guest.id }
    }

    /// The spot column's width, filled pill or empty, so every name and card
    /// starts at the same x.
    static let spotColumn: CGFloat = 44
    /// The spot pill's height, drawn inside a 44pt tap target.
    static let spotHeight: CGFloat = 28
    /// The × column's width (a 44pt target drawn smaller).
    static let actionColumn: CGFloat = 36
    /// A person's face at the head of their row.
    static let avatarSize: CGFloat = 32

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            // One list: the party, then "Bring a guest" as its last row —
            // never a second, outlined control squeezed into the rows'
            // columns.
            VStack(spacing: 0) {
                primaryRow
                ForEach(Array(model.party.guests.enumerated()), id: \.element.id) { index, guest in
                    Divider()
                    guestRow(guest, index: index)
                        .transition(.sessionsCollapse)
                }
                if model.offersPartyGuests {
                    Divider()
                    addGuestRow
                        .transition(.sessionsCollapse)
                }
                // Undo, for a few seconds after a guest is taken off: the
                // list's last row, inside its card, naming who left
                // ("Guest 1 removed").
                if let removed {
                    Divider()
                    undoRow(removed)
                        .transition(.sessionsCollapse)
                }
            }
            .padding(.horizontal, SessionsSpacing.md)
            .padding(.vertical, SessionsSpacing.xs)
            .sessionsCardSurface(padding: 0)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.string("session.party.heading"))
        }
        .sessionsAnimation(value: removed?.id)
        // A tick under the thumb as someone joins or leaves the party.
        .sensoryFeedback(.selection, trigger: model.party.guests.count)
        .sessionsAnimation(value: model.party.guests.map(\.id))
        .sessionsAnimation(value: model.offersPartyGuests)
        .sessionsAnimation(value: model.attendee)
    }

    /// Booking only for someone else, the first place is already a guest's.
    private var firstIsGuest: Bool { model.attendee == .guest }

    /// "Guest 1 removed", quiet, in the faces' column, with the undo arrow
    /// alone in the × column: "Undo" stays its name for VoiceOver.
    private func undoRow(_ removed: RemovedRow) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            Image(systemName: "person.badge.minus")
                .font(SessionsTypography.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(width: Self.avatarSize)
                .accessibilityHidden(true)
            Text(L10n.format("session.party.removed %@", removed.title))
                .font(SessionsTypography.rowSubtitle)
                .foregroundStyle(Color.sessionsSubduedText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                self.removed = nil
                Task { await model.restorePartyGuest(removed.guest) }
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(SessionsTypography.rowSubtitle.weight(.semibold))
                    .foregroundStyle(brand.surfacePrimaryText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("session.party.undo"))
        }
        .padding(.vertical, 2)
        .task(id: removed.id) {
            try? await Task.sleep(for: .seconds(6))
            if self.removed?.id == removed.id { self.removed = nil }
        }
    }

    /// "+1 credit", "+$42.00": one more place, in credits while the pass or
    /// membership paying — held, or bought with this booking — covers a
    /// guest too. An unlimited membership adds nothing per place.
    private var onePlaceCost: String? {
        switch model.nextPlaceCost {
        case .credits(let count): "+" + L10n.string("booking.creditCount \(count)")
        case .money(let cents): "+" + host.money(cents)
        case .included, nil: nil
        }
    }

    /// What the party's `place`th place costs, on its row (1 is the
    /// buyer's own): "1 credit" off the pass paying for it, else the class's
    /// price — so "Bring a guest"'s "+1 credit" adds to something. Nothing on
    /// an unlimited membership, or where each ticket type has its own price.
    private func rowCost(_ place: Int) -> String? {
        switch model.placeCost(place) {
        case .credits(let count): L10n.string("booking.creditCount \(count)")
        case .money(let cents): detail.ticketTypes.isEmpty ? host.money(cents) : nil
        case .included, nil: nil
        }
    }

    /// "Bring a guest", the list's last row: a quiet plus in the faces'
    /// column, the words on one line, and what one more place costs under
    /// them — never the accent: the booking's one strong action is Continue
    /// in the bar.
    private var addGuestRow: some View {
        Button {
            Task { await model.addPartyGuest() }
        } label: {
            HStack(spacing: SessionsSpacing.sm) {
                Image(systemName: "plus")
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(Color.sessionsSubduedText)
                    .frame(width: Self.avatarSize, height: Self.avatarSize)
                    .background(
                        Circle().strokeBorder(brand.surfacePrimaryText.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    )
                VStack(alignment: .leading, spacing: 0) {
                    // Counts the party: "Bring a guest", then "Bring
                    // another guest" ("Add another ticket" for tickets).
                    Text(L10n.string(model.party.guests.isEmpty
                        ? "session.party.add"
                        : detail.saysTicketsForPlaces ? "session.party.addTicket" : "session.party.addAnother"))
                        .font(SessionsTypography.rowTitle.weight(.regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    // What one more place costs, as the pass counts it.
                    if let cost = onePlaceCost {
                        PlaceCostText(cost)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(brand.surfacePrimaryText)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(model.isHolding ? 0.45 : 1)
        .disabled(model.isHolding)
        // Held as it was while the booking is made: not greyed, just
        // not tappable.
        .allowsHitTesting(model.canAddPartyGuest)
        .padding(.vertical, 2)
    }

    /// A person's face at the head of their row: the viewer's photo on their
    /// own place, a guest's initials once they have a name.
    private func personAvatar(name: String?, url: URL?) -> some View {
        Avatar(name: name, url: url, size: Self.avatarSize)
            .accessibilityHidden(true)
    }

    private var primaryName: String {
        switch model.attendee {
        case .guest: model.guestName.nilIfBlank ?? L10n.string("session.party.guest \(1)")
        case .myself: L10n.string("session.party.you")
        case .familyMember: attendeeLabel(model.attendee, detail: detail, partyWords: true)
        }
    }

    /// The first row's name, which is also where the buyer switches it
    /// between their own place and a guest's: just You or Guest. A child they
    /// manage is picked in "Who's attending?" beside the list.
    @ViewBuilder
    private var primaryTitle: some View {
        let options = model.attendeeOptions.filter { $0 == .myself || $0 == .guest }
        if options.count > 1 {
            Menu {
                Picker(selection: $model.attendee) {
                    ForEach(options, id: \.self) { option in
                        // "You" or "Guest", as on the web and Android; the row
                        // itself still numbers an unnamed guest.
                        Text(option == .guest
                            ? L10n.string("session.party.guestGeneric")
                            : attendeeLabel(option, detail: detail, partyWords: true)).tag(option)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.inline)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: SessionsSpacing.xs) {
                        Text(primaryName)
                            .font(SessionsTypography.rowTitleStrong)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(brand.surfacePrimaryText)
                    primaryCost
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(L10n.string("session.attendee.title"))
            .accessibilityValue(primaryName)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(primaryName)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(1)
                primaryCost
            }
        }
    }

    /// What the buyer's own place costs, under their name.
    @ViewBuilder
    private var primaryCost: some View {
        if let cost = rowCost(1) {
            PlaceCostText(cost)
                .transition(.opacity)
        }
    }

    /// The guests added after a first guest count on from there. Names the
    /// row for VoiceOver; on screen, the name field says who they are.
    private func guestTitle(_ guest: PartyGuest, index: Int) -> String {
        guest.name.nilIfBlank ?? L10n.string("session.party.guest \(index + 1 + (firstIsGuest ? 1 : 0))")
    }

    /// The first row: its spot and the You / Guest switch, with the card under
    /// them when it's a guest, in the switch's column.
    private var primaryRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The web's party grid: face, who, the spot on the trailing edge
            // (so the numbers line up down the list), then the × column —
            // kept empty here, so this row's pill sits over the guests'.
            HStack(spacing: SessionsSpacing.sm) {
                personAvatar(
                    name: model.attendee == .myself ? (detail.viewerName ?? model.viewerNameSeen) : primaryName,
                    url: model.attendee == .myself ? (detail.viewerAvatarURL ?? model.viewerAvatarSeen) : nil
                )
                // The name with what the place costs under it, so the row
                // keeps its width for the name rather than a cost column.
                primaryTitle
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.partySeated {
                    spot(0)
                        .frame(width: Self.spotColumn)
                }
                // The × column, kept once there are guests so this row's
                // pill sits over theirs.
                if reservesActionColumn {
                    Color.clear.frame(width: Self.actionColumn, height: 1)
                }
            }
            .frame(minHeight: 52)
            primaryFields
                .padding(.leading, Self.avatarSize + SessionsSpacing.sm)
                .padding(.trailing, (model.partySeated ? Self.spotColumn + SessionsSpacing.sm : 0) + (reservesActionColumn ? Self.actionColumn + SessionsSpacing.sm : 0))
        }
        .padding(.vertical, 2)
    }

    /// Guests have a × at their rows' end; the buyer's row keeps that column
    /// empty only then, so the spots line up down the list.
    private var reservesActionColumn: Bool { !model.party.guests.isEmpty }

    /// A guest's row. On a phone, a header line like the buyer's — their
    /// face, who they are with what their place costs, the spot and × at the
    /// end — and their name and email under it, across every point after the
    /// face: inline, the card was squeezed between the face and the spot and
    /// × columns. Wider (an iPad's regular width), the card sits on the line,
    /// the spot and × on its first row.
    @ViewBuilder
    private func guestRow(_ guest: PartyGuest, index: Int) -> some View {
        if stacksGuestCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                HStack(spacing: SessionsSpacing.sm) {
                    personAvatar(name: guest.name.nilIfBlank ?? guestTitle(guest, index: index), url: nil)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(guestTitle(guest, index: index))
                            .font(SessionsTypography.rowTitleStrong)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .lineLimit(1)
                        if let cost = rowCost(index + 2) {
                            PlaceCostText(cost)
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    if model.partySeated {
                        spot(index + 1)
                            .frame(width: Self.spotColumn)
                    }
                    removeButton(guest, index: index, height: 44)
                }
                .frame(minHeight: 52)
                guestFields(guest)
                    .padding(.leading, Self.avatarSize + SessionsSpacing.sm)
            }
            .padding(.top, 2)
        } else {
            HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                personAvatar(name: guest.name.nilIfBlank ?? guestTitle(guest, index: index), url: nil)
                    .frame(height: cardFirstLine)
                VStack(alignment: .leading, spacing: 0) {
                    guestFields(guest)
                    // What the guest's place costs, under their card — the
                    // buyer's sits under their name.
                    if let cost = rowCost(index + 2) {
                        PlaceCostText(cost)
                            .padding(.bottom, SessionsSpacing.sm)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.partySeated {
                    spot(index + 1)
                        .frame(width: Self.spotColumn, height: cardFirstLine)
                }
                removeButton(guest, index: index, height: max(cardFirstLine, 44))
            }
            .padding(.top, SessionsSpacing.sm)
        }
    }

    /// × to take a guest off: a quiet glyph on a 44pt target.
    private func removeButton(_ guest: PartyGuest, index: Int, height: CGFloat) -> some View {
        Button {
            Task {
                // Named as its row was, before the rows after it renumber.
                let title = guestTitle(guest, index: index)
                if let gone = await model.removePartyGuest(guest.id) { removed = RemovedRow(guest: gone, title: title) }
            }
        } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                // A tap target bigger than the glyph.
                .frame(width: Self.actionColumn, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isHolding)
        .accessibilityLabel(L10n.format("session.party.remove %@", guestTitle(guest, index: index)))
    }

    /// The row's seat: a pill that lets it go, or an empty dashed one the same
    /// size where the number will go.
    @ViewBuilder
    private func spot(_ index: Int) -> some View {
        let id = index < model.partySpots.count ? model.partySpots[index] : nil
        if let id, let label = model.seatLabel(id) {
            Button {
                Task { await model.releasePartySpot(id) }
            } label: {
                Text(label)
                    .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                    .foregroundStyle(brand.accentOnColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, SessionsSpacing.xs)
                    .frame(width: Self.spotColumn, height: Self.spotHeight)
                    .background(brand.accentColor, in: brand.radii.roundShape)
                    // Drawn at 28pt, tapped at 44pt.
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isHolding)
            .accessibilityLabel(String(format: L10n.string("showtimes.remove %@"), label))
        } else {
            // This person still needs a place, without a sentence.
            Capsule()
                .strokeBorder(brand.surfacePrimaryText.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                .frame(width: Self.spotColumn, height: Self.spotHeight)
                .accessibilityElement()
                .accessibilityLabel(L10n.string("session.party.pickSpot"))
        }
    }

    /// The first place booked for a guest: their name, and an email that is
    /// optional — until one is typed, the confirmation comes to the buyer —
    /// unless the business asks every guest for one.
    @ViewBuilder
    private var primaryFields: some View {
        if firstIsGuest {
            let requirement = detail.guestDetails
            let email = model.guestEmail.trimmingCharacters(in: .whitespacesAndNewlines)
            let nameError = model.guestName.nilIfBlank == nil
            let emailError = email.isEmpty ? requirement == .nameAndEmail : !SessionBookingModel.isEmail(email)
            fieldCard(
                id: "primary",
                name: $model.guestName,
                email: $model.guestEmail,
                namePlaceholder: nil,
                emailPlaceholder: requirement == .nameAndEmail ? nil : L10n.string("session.party.optional"),
                nameError: nameError,
                emailError: emailError
            )
        } else if let member = model.selectedFamilyMember, !member.eligible {
            SessionsInlineError(L10n.string("session.attendee.ineligible"))
                .padding(.bottom, SessionsSpacing.sm)
        }
    }

    private func guestFields(_ guest: PartyGuest) -> some View {
        let requirement = detail.guestDetails
        let problem = model.partyProblem(guest)
        return fieldCard(
            id: guest.id,
            name: Binding(
                get: { model.party.guests.first { $0.id == guest.id }?.name ?? "" },
                set: { model.setGuestName($0, for: guest.id) }
            ),
            email: Binding(
                get: { model.party.guests.first { $0.id == guest.id }?.email ?? "" },
                set: { model.setGuestEmail($0, for: guest.id) }
            ),
            namePlaceholder: requirement == .none ? L10n.string("session.party.optional") : nil,
            emailPlaceholder: requirement == .nameAndEmail ? nil : L10n.string("session.party.optional"),
            nameError: problem == .name,
            emailError: problem == .email
        )
    }

    /// A person's name and email as one grouped card with inline labels; a
    /// missing or mistyped value says so once the field has been left.
    private func fieldCard(
        id: String,
        name: Binding<String>,
        email: Binding<String>,
        namePlaceholder: String?,
        emailPlaceholder: String?,
        nameError: Bool,
        emailError: Bool
    ) -> some View {
        let nameId = "\(id).name"
        let emailId = "\(id).email"
        let showsNameError = nameError && left.contains(nameId)
        let showsEmailError = emailError && left.contains(emailId)
        return VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
            SessionsFieldGroup([
                SessionsField(
                    id: nameId,
                    label: L10n.string("session.party.name"),
                    placeholder: namePlaceholder,
                    kind: .name,
                    text: name,
                    isInvalid: showsNameError
                ),
                SessionsField(
                    id: emailId,
                    label: L10n.string("session.party.email"),
                    placeholder: emailPlaceholder,
                    kind: .email,
                    text: email,
                    isInvalid: showsEmailError
                ),
            ], onLeave: { left.insert($0) })
            if showsNameError {
                SessionsInlineError(L10n.string("session.party.nameError"))
            }
            if showsEmailError {
                SessionsInlineError(L10n.string("session.party.emailError"))
            }
        }
        .padding(.bottom, SessionsSpacing.sm)
        .sessionsAnimation(value: showsNameError)
        .sessionsAnimation(value: showsEmailError)
    }
}

/// What a place costs, at the end of a party row's name or card: "1 credit"
/// or "$28.00" on a person's row, "+1 credit" or "+$28.00" on "Bring a
/// guest" — one column, one face.
struct PlaceCostText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(SessionsTypography.rowSubtitle)
            .monospacedDigit()
            .foregroundStyle(Color.sessionsSubduedText)
            .lineLimit(1)
            .fixedSize()
    }
}

/// What "Your booking" comes to, at its foot when a separate checkout
/// follows: the same lines and amount due Pay will show, re-priced as
/// guests join. The web's `SessionLineItems` on the details step.
struct BookingPaymentSummary: View {
    let model: SessionBookingModel
    let detail: BookableSession
    /// Ends on the total. Off in the summary tray, which stands on a bar
    /// that already says it: the total is never said twice.
    var showsTotal = true
    /// The class line drawn quietly — a smaller face, regular weight, in the
    /// full ink — where the sheet already names it and its day above
    /// (the checkout's subheading, the booking sheet's card), so what pays
    /// for it reads first. Its second line is then the spots held, never
    /// the date said a second time.
    var quietItems = false
    /// With `quietItems`, the class line's second line says the spots held
    /// ("Place 3"): over Pay, where nothing else on the sheet says them. Off
    /// in the booking sheet's tray, whose party list just above says them,
    /// as on Android.
    var showsHeldSeats = false

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.businessVocabulary) private var vocabulary
    /// How wide the class line's lead stands, so the pass under it takes the
    /// same column and the two rows' text starts on one edge.
    @State private var leadWidth: CGFloat = SummaryLeadMetrics.column

    /// The pass or membership paying for the places, when one is.
    private var spending: BookingCreditOption? {
        model.spendingCreditId.flatMap { id in model.creditOptions.first { $0.id == id } }
    }

    /// What a spent pass covers, in what it counts: "2 credits", or
    /// "Included" on an unlimited pass or membership.
    private func covered(_ option: BookingCreditOption) -> String {
        option.creditsRemaining == nil
            ? L10n.string("booking.creditTotal.included")
            : L10n.string("booking.creditCount \(option.credits(for: model.placesCount))")
    }

    /// The web's payment summary: one tinted block in the order a receipt
    /// reads, each section set apart by a rule so a qualifier never reads as
    /// one more thing bought — what is being bought, then what changes its
    /// price (smaller, quieter), then the pass that pays for it on its own
    /// strip, then the total.
    var body: some View {
        VStack(spacing: 0) {
            section {
                if let pass = model.buyingPass {
                    // Buying a pass reads as one order, as on the web: the
                    // pass first — it is what the amount pays for — then
                    // the class it covers, with the credits it takes.
                    passRow(pass)
                    // One class line counts the whole party's credits; a
                    // line per ticket type just says it is covered.
                    let credits = pass.sessionCount == nil || model.tickets.sellsTicketTypes
                        ? nil : L10n.string("booking.creditCount \(model.buyingPassCreditsUsed)")
                    let covered = [L10n.string("booking.covered"), credits].compactMap { $0 }.joined(separator: " · ")
                    classLines(amount: { _ in covered }, subdued: true)
                } else if spending != nil {
                    // The pass's strip below says what it covers, once: the
                    // class line gives its whole width to what is booked.
                    classLines(amount: nil, subdued: false)
                } else {
                    // A class at the server's subtotal once it has quoted, as
                    // the web prints it: before tax, so a business whose
                    // prices include tax shows the class, then the tax inside
                    // it, adding up to what is charged.
                    classLines(amount: { host.moneyOrFree($0) }, subdued: false, quoted: model.previewTotals?.subtotal)
                }
            }
            let adjustments = adjustmentRows
            if !adjustments.isEmpty {
                rule
                section {
                    ForEach(adjustments, id: \.label) { row in
                        HStack {
                            Text(row.label)
                            Spacer(minLength: SessionsSpacing.sm)
                            Text(row.value).monospacedDigit()
                        }
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if model.buyingPass == nil, let option = spending {
                rule
                // What pays: a plain row of the summary, edge to edge like
                // the class line, marked with its card. Two lines tall
                // either way, so an unlimited membership (no balance line)
                // stands as tall as a counted pass.
                HStack(alignment: .center, spacing: SessionsSpacing.sm) {
                    // The card as wide as the class line's avatar, in the
                    // lead's column: the pass's name starts where the class's
                    // title does.
                    PaymentMethodTile(method: .pass(businessName: detail.businessName, iconURL: detail.businessIconURL, membership: option.kind == .membership), width: SummaryLeadMetrics.avatar)
                        .frame(width: leadWidth, alignment: .leading)
                    // Two lines' height held by a hidden pair, and the
                    // name centred in it when there's no balance line, level
                    // with the value at the end.
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: " ").font(SessionsTypography.rowTitle)
                            Text(verbatim: " ").font(SessionsTypography.caption)
                        }
                        .hidden()
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.name)
                                .font(SessionsTypography.rowTitle)
                                .foregroundStyle(brand.surfacePrimaryText)
                            if let balance = creditSummaryDetail(option, units: model.placesCount) {
                                Text(balance)
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: SessionsSpacing.sm)
                    // The one place the order says what the pass covers: the
                    // class line above it carries no value.
                    Text(covered(option))
                        .font(SessionsTypography.rowSubtitle)
                        .monospacedDigit()
                        .foregroundStyle(brand.surfacePrimaryText)
                        .fixedSize()
                }
                .padding(SessionsSpacing.md)
                .accessibilityElement(children: .combine)
            }
            if showsTotal {
                rule
                section {
                    SessionsSummaryRow(
                        L10n.string("checkout.amountDue"),
                        // A gift card paying it all leaves $0.00 due,
                        // under its own line, never "Free".
                        value: model.buyingPass == nil
                            ? (model.creditTotal(money: host.money) ?? (model.giftCardPaysInFull ? host.money(0) : host.moneyOrFree(model.amountDue)))
                            : host.moneyOrFree(model.amountDue),
                        emphasis: .total
                    )
                }
            }
        }
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sessionsAnimation(value: model.amountDue)
        .sessionsAnimation(value: model.buyPassId)
    }

    private func section<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: SessionsSpacing.sm) { content() }
            .padding(SessionsSpacing.md)
    }

    private var rule: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
    }

    /// The subtotal, then discount, tax, tip and donation: what qualifies the
    /// items. The web's rule: a subtotal is drawn only above something that
    /// changes the price, since alone it would just restate the items.
    private var adjustmentRows: [(label: String, value: String)] {
        guard let totals = model.previewTotals else { return [] }
        var rows: [(label: String, value: String)] = []
        if model.buyingPass == nil, totals.discount > 0 {
            rows.append((L10n.string("showtimes.discount"), "−\(host.money(totals.discount))"))
        }
        for row in checkoutTaxRows(lines: totals.taxLines, taxCents: totals.tax, fallbackLabel: L10n.string("booking.tax")) {
            rows.append((row.label, host.money(row.cents)))
        }
        if model.buyingPass == nil {
            if totals.tip > 0 { rows.append((L10n.string("booking.tip"), host.money(totals.tip))) }
            if totals.donation > 0 { rows.append((L10n.string("booking.donationLine"), host.money(totals.donation))) }
            // What the gift card pays, last: the amount due under it is
            // what the card is charged.
            if model.giftCardCredit > 0 { rows.append((L10n.string("checkout.giftCard"), "−\(host.money(model.giftCardCredit))")) }
        }
        guard !rows.isEmpty else { return [] }
        return [(L10n.string("checkout.subtotal"), host.money(totals.subtotal))] + rows
    }

    /// What is being booked. A class is one line that says who runs it, with
    /// their photo, and when — the short way — and which spot; ticket types
    /// keep their plain lines.
    @ViewBuilder
    /// `amount` is `nil` when a pass or membership pays: its own line says
    /// what it covers, so the class line says no value at all.
    private func classLines(amount: ((Int) -> String)?, subdued: Bool, quoted: Int? = nil) -> some View {
        if model.tickets.sellsTicketTypes {
            // Once quoted, each band's share of the server's subtotal, so the
            // bands add up to the Subtotal under them — which, at a business
            // whose prices include tax, is the prices with their tax out.
            let listed = lines.map(\.amount)
            let tax = model.previewTotals?.tax ?? 0
            let amounts = quoted.flatMap { subtotal in
                tax > 0 && listed.reduce(0, +) == subtotal + tax ? apportionCents(listed, to: subtotal) : nil
            } ?? listed
            ForEach(Array(lines.enumerated()), id: \.element.label) { index, line in
                if let amount {
                    SessionsSummaryRow(line.label, value: amount(amounts[index]))
                } else {
                    Text(line.label)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if let line = lines.first {
            // The class and its count, then when — the short way — and
            // nothing else: the spots and the party are the sheet's, above.
            HStack(alignment: .top, spacing: SessionsSpacing.sm) {
                summaryLead
                    // Smaller, in the same column, so the pass under it
                    // still starts on its edge.
                    .scaleEffect(quietItems ? 0.8 : 1, anchor: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.label)
                        .font(quietItems ? SessionsTypography.rowSubtitle : SessionsTypography.rowTitle)
                        // In the full ink either way: it is what is being
                        // bought, as the web's summary draws it.
                        .foregroundStyle(brand.surfacePrimaryText)
                    if let second = quietItems
                        ? (showsHeldSeats ? seatsLabel(model.heldSeatLabels, spots: !detail.saysTicketsForPlaces) : nil)
                        : detail.relativeWhen() {
                        Text(second)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let amount {
                    Text(amount(quoted ?? line.amount))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(subdued ? Color.sessionsSubduedText : brand.surfacePrimaryText)
                        // The amount never truncates; the line's text wraps instead.
                        .fixedSize()
                        .padding(.leading, SessionsSpacing.sm)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// What the class's line leads with, as the "Your booking" card does: a
    /// production's poster, else who runs it with the business's mark on the
    /// corner (or the mark alone) — never the class's photo.
    @ViewBuilder private var summaryLead: some View {
        if detail.isPerformance, let poster = detail.posterURL.flatMap({ URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }) {
            SummaryThumbnail(url: poster)
        } else {
            BookingPeopleLead(
                staff: detail.staff.enumerated().map { index, person in
                    BookingFace(
                        id: "staff-\(index)",
                        name: person.name,
                        url: person.imageURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
                    )
                },
                businessMark: BookingFace(
                    id: "business",
                    name: detail.businessName,
                    url: detail.businessIconURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
                ),
                ground: brand.surfacePrimaryBackground,
                size: .compact
            )
            .frame(minWidth: SummaryLeadMetrics.column, minHeight: SummaryLeadMetrics.column, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leadWidth = $0 }
        }
    }

    /// The pass being bought, with what it holds and its price: the order's
    /// lead line, drawn as the product checkout's summary draws a pass — its
    /// small card, its name over what it holds, the price beside it.
    private func passRow(_ pass: BuyablePass) -> some View {
        HStack(alignment: .top, spacing: SessionsSpacing.sm) {
            PassTile(pass: pass, issuer: ProductCardIssuer(name: detail.businessName, iconURL: detail.businessIconURL))
            VStack(alignment: .leading, spacing: 2) {
                Text(pass.name)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                Text(pass.summary(vocabulary, timeZone: detail.timeZone))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            Text(host.moneyOrFree(model.previewTotals?.subtotal ?? pass.effectivePrice))
                .font(SessionsTypography.rowTitleStrong)
                .monospacedDigit()
                .foregroundStyle(brand.surfacePrimaryText)
        }
        .accessibilityElement(children: .combine)
    }

    /// One line per ticket type picked, the ticket alone, then a line per
    /// distinct fee ("Facility fee ($6.00 × 2)"): together they add up to the
    /// all-in price the picker shows. A class: its price, for each person
    /// in the party ("Wheels × 3").
    private var lines: [(label: String, amount: Int)] {
        if model.tickets.sellsTicketTypes {
            let tickets: [(label: String, amount: Int)] = model.tickets.types.compactMap { type in
                let quantity = model.tickets.quantity(type)
                guard quantity > 0 else { return nil }
                let label = type.soldInSets
                    ? L10n.format("booking.ticketSetLine %lld %@", quantity, type.name)
                    : L10n.format("booking.ticketLine %lld %@", quantity, type.name)
                return (label, (type.unitPrice - type.feeAmount) * quantity)
            }
            let fees: [(label: String, amount: Int)] = model.tickets.feeLines.map { fee in
                (
                    String(
                        format: L10n.string("session.ticketFeeLine %@ %@ %lld"),
                        fee.name ?? L10n.string("session.ticketFee"), host.money(fee.amount), fee.count
                    ),
                    fee.amount * fee.count
                )
            }
            return tickets + fees
        }
        let count = model.party.size
        return [(count > 1 ? "\(detail.title) × \(count)" : detail.title, detail.price * count)]
    }
}

/// A production's line picture: its poster, as the web's summary leads a
/// show's line with it.
/// The order summary's lead column: the class line's avatar (a compact
/// `BookingPeopleLead`'s one face) and the column it stands in.
enum SummaryLeadMetrics {
    static let avatar: CGFloat = 36
    static let column: CGFloat = 40
}

private struct SummaryThumbnail: View {
    let url: URL?

    @Environment(\.brandTheme) private var brand

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(brand.placeholderFill)
            .overlay {
                if let url {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                    }
                }
            }
            .frame(width: SummaryLeadMetrics.column, height: SummaryLeadMetrics.column)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The pass being bought as its small card — its artwork, else the brand's
/// accent, with the business's mark — the way every summary draws it.
private struct PassTile: View {
    let pass: BuyablePass
    let issuer: ProductCardIssuer

    @Environment(VerticalsHost.self) private var host

    var body: some View {
        ProductMiniCard(
            kind: .pass,
            issuer: issuer,
            artURL: pass.imageURL.flatMap { URL(string: $0.relativeString, relativeTo: host.webOrigin)?.absoluteURL }
        )
        .padding(.top, 2)
    }
}

/// Re-runs the inline-pay hold when paying moves onto "Your booking", the
/// party changes size, or the fresh read replaces the kept answer.
struct InlineHoldKey: Hashable {
    let paysInline: Bool
    let places: Int
    let fresh: Bool
}

/// What an attendee option is called: the buyer, a child they manage, or a
/// guest — in the party list's words ("You", "Guest 1") there.
func attendeeLabel(_ option: Attendee, detail: BookableSession, partyWords: Bool = false) -> String {
    switch option {
    case .myself:
        return partyWords ? L10n.string("session.party.you") : L10n.string("session.attendee.myself")
    case .guest:
        return partyWords ? L10n.string("session.party.guest \(1)") : L10n.string("session.attendee.guest")
    case .familyMember(let id):
        guard let member = detail.familyMembers.first(where: { $0.id == id }) else { return "" }
        var text = member.age.map { String(format: L10n.string("session.attendee.childAge %@ %lld"), member.name, $0) } ?? member.name
        if !member.eligible { text += " · " + L10n.string("session.attendee.notEligible") }
        return text
    }
}

/// Who the booking is for: the viewer, a child they manage, or a guest.
private struct AttendeePicker: View {
    @Bindable var model: SessionBookingModel
    let detail: BookableSession

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(L10n.string("session.attendee.title")).font(SessionsTypography.rowTitleStrong)
            ChoiceList(options: model.attendeeOptions.map { ($0, label($0)) }, selection: $model.attendee)

            if let member = model.selectedFamilyMember, !member.eligible {
                SessionsInlineError(L10n.string("session.attendee.ineligible"))
            }

            // With the party list showing, a guest's details sit on its row.
            if model.attendee == .guest, !model.showsPartyList {
                TextField(L10n.string("session.guest.name"), text: $model.guestName)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.name)
                TextField(L10n.string("session.guest.email"), text: $model.guestEmail)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.emailAddress)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
            }
        }
    }

    private func label(_ option: Attendee) -> String {
        attendeeLabel(option, detail: detail)
    }
}

/// The session booking screen while it loads: the poster header, a ticket
/// picker card and the description, in the loaded screen's own spacing.
struct SessionBookingSkeleton: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // The summary card's own shape, so the loaded card lands in place.
                HStack(spacing: SessionsSpacing.md) {
                    SkeletonView(cornerRadius: \.round).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        SkeletonText(characters: 18, font: SessionsTypography.rowTitleStrong)
                        SkeletonText(characters: 26, font: SessionsTypography.rowSubtitle)
                        SkeletonText(characters: 20, font: SessionsTypography.rowSubtitle)
                    }
                    Spacer(minLength: 0)
                }
                .sessionsCardSurface(padding: SessionsSpacing.md)
                SessionsCard {
                    VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                        ForEach(0..<2, id: \.self) { _ in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    SkeletonText(characters: 12, font: SessionsTypography.rowTitle)
                                    SkeletonText(characters: 6, font: SessionsTypography.caption)
                                }
                                Spacer()
                                SkeletonView(cornerRadius: \.button).frame(width: 96, height: 32)
                            }
                        }
                    }
                }
                SkeletonText(characters: 40, font: SessionsTypography.rowSubtitle, lines: 3)
            }
            .padding()
        }
        .scrollDisabled(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }
}

/// The business's donation message, as inline Markdown (bold, italic, links,
/// line breaks kept). A web link opens in an in-app browser over checkout,
/// so the buyer never leaves the sheet they were paying in; any other kind of
/// link is ignored.
struct DonationMessageText: View {
    let markdown: String
    #if os(iOS)
    @State private var link: BrowserLink?
    #endif

    static func attributed(_ markdown: String) -> AttributedString {
        (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(markdown)
    }

    var body: some View {
        Text(Self.attributed(markdown))
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(Color.sessionsSubduedText)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                    return .discarded
                }
                #if os(iOS)
                link = BrowserLink(url: url)
                return .handled
                #else
                return .systemAction
                #endif
            })
            #if os(iOS)
            .sheet(item: $link) { link in
                SessionsSafariView(url: link.url).ignoresSafeArea()
            }
            #endif
    }
}


/// `amounts` scaled to sum to exactly `total`, each rounded down and the
/// cents left over handed to the largest fractions. The web's
/// `apportionCents`, so every client shows the same lines.
func apportionCents(_ amounts: [Int], to total: Int) -> [Int] {
    let sum = amounts.reduce(0, +)
    guard sum > 0, sum != total else { return amounts }
    let exact = amounts.map { Double($0) * Double(total) / Double(sum) }
    var shares = exact.map { Int($0.rounded(.down)) }
    var left = total - shares.reduce(0, +)
    for index in exact.indices.sorted(by: { (exact[$0] - exact[$0].rounded(.down)) > (exact[$1] - exact[$1].rounded(.down)) || ((exact[$0] - exact[$0].rounded(.down)) == (exact[$1] - exact[$1].rounded(.down)) && $0 < $1) }) where left > 0 {
        shares[index] += 1
        left -= 1
    }
    return shares
}
