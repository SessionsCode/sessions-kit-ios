import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// "Book a time" — the activities a business lets buyers book, with the web's
/// practitioner filter. Renders nothing for a business that offers none.
public struct BookingSection: View {
    private let handle: String?
    private let provided: BookingSectionModel?

    @Environment(VerticalsHost.self) private var host
    @State private var owned: BookingSectionModel?
    /// The handle `owned` was made for.
    @State private var ownedHandle: String?

    public init(handle: String) {
        self.handle = handle
        self.provided = nil
    }

    /// Renders a model the host loads, so the host can tell whether the business
    /// takes bookings (a booking-only business has no class schedule).
    public init(model: BookingSectionModel) {
        self.handle = nil
        self.provided = model
    }

    public var body: some View {
        // A VStack, not a Group: `.task` on an empty Group never runs.
        VStack(alignment: .leading, spacing: 0) {
            if let model = provided ?? owned, !model.activities.isEmpty {
                BookingList(model: model)
            }
        }
        // Made on appear, not in the task, so a kept answer draws on the
        // first frame rather than after a blank one.
        .onAppear { makeOwned() }
        .task(id: handle) {
            guard provided == nil, let model = makeOwned() else { return }
            await model.load()
        }
    }

    /// The model this view loads itself, for the current handle.
    @discardableResult
    private func makeOwned() -> BookingSectionModel? {
        guard let handle, provided == nil else { return nil }
        if let owned, ownedHandle == handle { return owned }
        let model = BookingSectionModel(host: host, handle: handle)
        owned = model
        ownedHandle = handle
        return model
    }
}

private struct BookingList: View {
    @Bindable var model: BookingSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SectionHeader(L10n.string("booking.title"), subtitle: L10n.string("booking.subtitle"))
            if model.practitioners.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: SessionsSpacing.sm) {
                        FilterChip(title: L10n.string("booking.allPractitioners"), selected: model.practitionerFilter == nil) {
                            model.practitionerFilter = nil
                        }
                        ForEach(model.practitioners) { practitioner in
                            FilterChip(title: practitioner.name, selected: model.practitionerFilter == practitioner.id) {
                                model.practitionerFilter = practitioner.id
                            }
                        }
                    }
                }
            }
            ForEach(model.visibleActivities) { activity in
                VerticalsLink(.booking(activity)) {
                    BookableActivityCard(activity: activity)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct FilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    @Environment(\.brandTheme) private var brand

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(SessionsTypography.caption.weight(.semibold))
                .padding(.horizontal, SessionsSpacing.md)
                .padding(.vertical, SessionsSpacing.xs + 2)
                .foregroundStyle(selected ? brand.accentOnColor : brand.surfacePrimaryText)
                .background(selected ? brand.accentColor : brand.surfacePrimaryBackground, in: brand.radii.roundShape)
                .overlay { brand.radii.roundShape.stroke(selected ? .clear : brand.surfacePrimaryBorder, lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }
}

struct BookableActivityCard: View {
    let activity: BookableActivity

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            ZStack {
                RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                    .fill(brand.accentColor.opacity(0.14))
                if let url = activity.imageURL {
                    AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                } else {
                    Image(systemName: "calendar.badge.clock")
                        .font(.title2)
                        .foregroundStyle(brand.accentTextColor)
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))

            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                Text(activity.name)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                if !activity.practitioners.isEmpty {
                    Text(L10n.names(activity.practitioners.map(\.name), width: .narrow))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .lineLimit(1)
                }
                if let summary = activity.priceSummary(host) {
                    Text(summary)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.sessionsSubduedText)
                .padding(.top, SessionsSpacing.xs)
        }
        .sessionsCardSurface(padding: SessionsSpacing.md)
        .contentShape(Rectangle())
    }
}

/// Book a time with one activity: choose services, a day and an open start,
/// then check out — the web's booking grid and `BookingCheckoutSheet`.
public struct AppointmentBookingView: View {
    let activity: BookableActivity
    /// A time the host already picked (Sessions Kit's `start`): the strip
    /// opens on its day with that time chosen, when it's still open.
    let initialStart: Date?

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: AppointmentBookingModel?
    @State private var checkingOut = false

    public init(activity: BookableActivity, initialStart: Date? = nil) {
        self.activity = activity
        self.initialStart = initialStart
    }

    public var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                // The model is built on the first `.task` tick; until then
                // draw the day header and slot grid it will fill.
                ScrollView {
                    VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                        SkeletonText(characters: 22, font: SessionsTypography.rowTitleStrong)
                        SlotGridSkeleton()
                    }
                    .padding()
                }
                .scrollDisabled(true)
            }
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(activity.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if model == nil {
                let model = AppointmentBookingModel(host: host, activity: activity, now: max(initialStart ?? .now, .now))
                self.model = model
                await model.loadSlots()
                if let initialStart,
                   let slot = model.slots.first(where: { abs($0.startAt.timeIntervalSince(initialStart)) < 60 }) {
                    model.selectedSlot = slot
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ model: AppointmentBookingModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                if let description = activity.description?.nilIfBlank {
                    Text(description)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }

                if !activity.practitioners.isEmpty {
                    VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                        SectionHeader(L10n.string("booking.practitioners"))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: SessionsSpacing.md) {
                                ForEach(activity.practitioners) { practitioner in
                                    HStack(spacing: SessionsSpacing.sm) {
                                        Avatar(name: practitioner.name, url: practitioner.imageURL, thumbHash: practitioner.thumbHash, size: 32)
                                        Text(practitioner.name).font(SessionsTypography.rowSubtitle)
                                    }
                                    .padding(.trailing, SessionsSpacing.sm)
                                }
                            }
                        }
                    }
                }

                if activity.pricingMode == .services {
                    ServicePicker(model: model)
                }

                DaySlotPicker(model: model)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SessionsActionBar {
                SessionsSummaryRow(
                    String(format: L10n.string("booking.summary %lld"), model.durationMinutes),
                    value: host.moneyOrFree(model.basePrice),
                    emphasis: .total
                )
            } action: {
                // Signed out, Continue signs the viewer in first and then
                // opens the checkout for the same slot — the label doesn't
                // change, and there's no second tap.
                // Signed out, Continue signs the viewer in first — unless the
                // business takes guests, when the checkout collects their
                // details instead.
                Button {
                    if host.isSignedIn || model.guest != nil {
                        checkingOut = true
                    } else {
                        host.requestSignIn(for: .book(
                            model.activity.name,
                            on: model.selectedSlot?.startAt,
                            with: model.activity.businessName
                        )) { checkingOut = true }
                    }
                } label: {
                    Text(L10n.string("booking.continue"))
                }
                .buttonStyle(.sessions(.primary))
                .disabled(model.selectedSlot == nil)
            }
        }
        .sheet(isPresented: $checkingOut) {
            AppointmentCheckoutSheet(model: model)
                .environment(host)
                .brandedSheet(brand)
        }
    }
}

private struct ServicePicker: View {
    let model: AppointmentBookingModel

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(L10n.string("booking.service"))
            ForEach(model.activity.primaryServices) { service in
                row(service, selected: model.primaryServiceId == service.id, radio: true) {
                    model.primaryServiceId = service.id
                }
            }
            if !model.activity.addOns.isEmpty {
                Text(L10n.string("booking.addOns"))
                    .font(SessionsTypography.rowTitleStrong)
                    .padding(.top, SessionsSpacing.sm)
                ForEach(model.activity.addOns) { service in
                    row(service, selected: model.addOnIds.contains(service.id), radio: false) {
                        model.toggleAddOn(service.id)
                    }
                }
            }
        }
    }

    private func row(_ service: BookableService, selected: Bool, radio: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: SessionsSpacing.md) {
                Image(systemName: radio
                    ? (selected ? "largecircle.fill.circle" : "circle")
                    : (selected ? "checkmark.square.fill" : "square"))
                    .font(.title3)
                    .foregroundStyle(selected ? brand.accentTextColor : Color.sessionsSubduedText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name).font(SessionsTypography.rowTitle).foregroundStyle(.primary)
                    if let description = service.description?.nilIfBlank {
                        Text(description)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .lineLimit(2)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text((service.isAddOn ? "+" : "") + host.moneyOrFree(service.price))
                        .font(SessionsTypography.rowTitleStrong)
                    if service.durationMinutes > 0 {
                        Text(String(format: L10n.string("booking.minutes %lld"), service.durationMinutes))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
            }
            .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
        }
        .buttonStyle(.plain)
    }
}

private struct DaySlotPicker: View {
    @Bindable var model: AppointmentBookingModel

    @Environment(\.brandTheme) private var brand

    private var days: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<28).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            SectionHeader(L10n.string("booking.chooseTime"))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: SessionsSpacing.sm) {
                        ForEach(days, id: \.self) { day in
                            let selected = Calendar.current.isDate(day, inSameDayAs: model.selectedDay)
                            let open = model.daysWithSlots().contains(day)
                            Button {
                                model.selectedDay = day
                            } label: {
                                VStack(spacing: 2) {
                                    Text(day.formatted(SessionsDateFormat.style().weekday(.abbreviated)))
                                        .font(SessionsTypography.caption)
                                    Text(day.formatted(SessionsDateFormat.style().day()))
                                        .font(SessionsTypography.rowTitleStrong)
                                    brand.radii.roundShape
                                        .fill(open ? (selected ? brand.accentOnColor : brand.accentColor) : .clear)
                                        .frame(width: 5, height: 5)
                                }
                                .frame(width: 48, height: 64)
                                .foregroundStyle(selected ? brand.accentOnColor : brand.surfacePrimaryText)
                                .background(
                                    selected ? brand.accentColor : brand.surfacePrimaryBackground,
                                    in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .id(day)
                        }
                    }
                }
                .onChange(of: model.selectedDay) { _, day in
                    withAnimation { proxy.scrollTo(Calendar.current.startOfDay(for: day), anchor: .center) }
                }
            }

            Text(model.selectedDay.formatted(SessionsDateFormat.style().weekday(.wide).month(.wide).day()))
                .font(SessionsTypography.rowTitleStrong)

            let slots = model.slotsForSelectedDay
            if model.isLoadingSlots && slots.isEmpty {
                SlotGridSkeleton()
            } else if slots.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    Text(L10n.string("booking.noTimes"))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                    if let next = model.nextAvailability {
                        Button(String(format: L10n.string("booking.nextAvailable %@"), next.formatted(SessionsDateFormat.style().weekday(.abbreviated).month(.abbreviated).day()))) {
                            model.showNextAvailability()
                        }
                        .buttonStyle(.sessions(.secondary, fullWidth: false))
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: SessionsSpacing.sm)], spacing: SessionsSpacing.sm) {
                    ForEach(slots) { slot in
                        let selected = model.selectedSlot == slot
                        Button {
                            model.selectedSlot = slot
                        } label: {
                            VStack(spacing: 0) {
                                Text(SessionsDateFormat.time(slot.startAt))
                                    .font(SessionsTypography.rowTitleStrong.monospacedDigit())
                                if let remaining = slot.spotsRemaining, let capacity = slot.capacity, remaining < capacity,
                                   RemainingCount.isShown(remaining, capacity: capacity) {
                                    Text(L10n.string("booking.left \(remaining)"))
                                        .font(SessionsTypography.caption)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selected ? brand.accentOnColor : brand.accentTextColor)
                            .background(
                                selected ? brand.accentColor : brand.accentColor.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: brand.radii.sm, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let error = model.error {
                SessionsInlineError(error)
            }
        }
        .sessionsAnimation(value: model.isLoadingSlots)
        .sessionsAnimation(value: model.error)
    }
}

/// The open-times grid while slots load: the same adaptive columns and
/// 44 pt chips the real grid draws.
struct SlotGridSkeleton: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: SessionsSpacing.sm)], spacing: SessionsSpacing.sm) {
            ForEach(0..<8, id: \.self) { _ in
                SkeletonView(cornerRadius: \.sm)
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("common.loading"))
    }
}

/// Payment, tip, intake questions and the priced summary, then book.
struct AppointmentCheckoutSheet: View {
    @Bindable var model: AppointmentBookingModel

    @Environment(\.dismiss) private var dismiss
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    /// The itemized order, which the bar grows into.
    @State private var showsSummary = false

    var body: some View {
        NavigationStack {
            Group {
                if case .booked(let requested) = model.phase {
                    confirmation(requested: requested)
                } else {
                    form
                }
            }
            .brandedSheetSurface(brand)
            // The details step names itself, as a class's booking step does;
            // booked, the sheet is the appointment's own.
            .navigationTitle(model.phase.isBooked ? model.activity.name : L10n.string("booking.yourBooking"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if model.phase == .choosing {
                    SessionsCloseToolbarItem()
                }
                // Booked, the sheet is finished: Done's checkmark where iOS
                // puts it.
                if model.phase.isBooked {
                    SessionsConfirmToolbarItem(.done)
                }
            }
        }
        .interactiveDismissDisabled(model.phase == .submitting)
        .task { model.schedulePreview() }
        // The gift cards the buyer holds here: the best of them is offered
        // as a way to pay, chosen unless a pass or membership pays.
        .task(id: host.isSignedIn) { await model.loadHeldGiftCards() }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                // What is booked, as a class's booking step leads.
                model.activity.summaryCard(when: whenLabel ?? "")

                if model.checksOutAsGuest, let guest = model.guest {
                    GuestBuyerForm(guest: guest)
                        .onChange(of: guest.email) { model.schedulePreview() }
                }

                // The order's own questions, then how it is paid — the web's
                // order.
                if !model.form.visibleBlocks.isEmpty {
                    RegistrationFormView(form: model.form, businessName: model.activity.businessName)
                }

                if model.heldGiftCard != nil {
                    // A gift card the buyer holds here joins the ways to pay,
                    // after their passes, as the session checkout orders it.
                    // Short of the total, it pays what it can and the card
                    // form for the rest sits under it.
                    CheckoutPaymentSection(
                        testMode: model.isTestMode,
                        testCard: $model.testCard,
                        cardSelected: model.payment == .card || model.giftCardRemainder > 0,
                        cardFormInOptions: true
                    ) {
                        PaymentOptionList(
                            rows: paymentRows,
                            selection: Binding(get: { model.payment }, set: { model.choosePayment($0) })
                        ) { payment in
                            switch payment {
                            case .card:
                                CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                            case .heldGiftCard:
                                if model.giftCardRemainder > 0 {
                                    CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                                }
                            case .credit:
                                EmptyView()
                            }
                        }
                    }
                    .disabled(model.phase == .submitting)
                } else if !model.creditOptions.isEmpty {
                    CheckoutPaymentSection(
                        testMode: model.isTestMode,
                        testCard: $model.testCard,
                        cardSelected: model.creditId == nil && model.basePrice > 0
                    ) {
                        ChoiceList(
                            options: [(ID?.none, L10n.string("payment.card"))] + model.creditOptions.map { option in
                                (ID?.some(option.id), creditLabel(option, units: model.increments))
                            },
                            selection: $model.creditId
                        )
                    }
                    .disabled(model.phase == .submitting)
                } else if model.basePrice > 0 {
                    CheckoutPaymentSection(testMode: model.isTestMode, testCard: $model.testCard)
                        .disabled(model.phase == .submitting)
                }

                if model.activity.acceptsTips, model.creditId == nil, model.basePrice > 0 {
                    SessionsFormSection(L10n.string("booking.tip")) {
                        Picker(L10n.string("booking.tip"), selection: $model.tipPercent) {
                            Text(L10n.string("booking.noTip")).tag(0)
                            ForEach([15, 18, 20], id: \.self) { Text("\($0)%").tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if let error = model.error {
                    SessionsInlineError(error)
                }
            }
            .sessionsAnimation(value: model.error)
            .padding()
            .dismissesKeyboardOnTap()
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        // The session checkout's bar: the total on one line over a
        // full-width Book, the total raising the itemized order as a tray
        // out of the bar.
        .sessionsSummaryTray(
            isPresented: $showsSummary,
            isBusy: model.phase == .submitting && !host.isPresentingPayment,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            orderSummary
        } bar: {
            SessionsActionBar(showsHairline: !showsSummary && model.phase != .submitting) {
                SessionsSummaryToggle(
                    // What is being booked; the button says the amount.
                    model.activity.name,
                    isPresented: $showsSummary,
                    accessibilityHint: L10n.string("booking.orderSummary.hint")
                )
            } action: {
                Button {
                    // The order summary stays up while it is booked, the
                    // progress line running along the bar.
                    Task { await model.submit() }
                } label: {
                    SessionsAmountButtonLabel(verb: bookVerb, amount: payAmount, spokenLabel: [bookVerb, payAmount].compactMap { $0 }.joined(separator: ", "))
                        .contentTransition(.opacity)
                }
                .buttonStyle(.sessions(.primary, isLoading: model.phase == .submitting))
                .disabled(!model.canSubmit)
            }
        }
        // A refusal is said in the sheet under the order summary: put it
        // away so the buyer reads it.
        .onChange(of: model.error) { _, error in
            if error != nil { showsSummary = false }
        }
    }

    /// What the button charges after its verb: what the card is charged
    /// (past a held gift card's share), or the credits the pass picked
    /// spends — never a dollar figure the credits cancel out. Nil when
    /// nothing is charged: free, or a gift card paying it all.
    private var payAmount: String? {
        if let credits = creditsTotal { return credits }
        if model.giftCardCredit > 0 {
            return model.giftCardRemainder > 0 ? host.money(model.giftCardRemainder) : nil
        }
        return model.totalBeforeGiftCard > 0 ? host.money(model.totalBeforeGiftCard) : nil
    }

    /// Request where the business approves it; Pay when money is charged,
    /// else Book.
    private var bookVerb: String {
        if model.activity.requiresApproval { return L10n.string("booking.request") }
        if creditsTotal == nil, payAmount != nil { return L10n.string("checkout.pay", table: .products) }
        return L10n.string("booking.book")
    }

    /// The itemized order the bar raises: the appointment at its price, then
    /// what changes it. Its total is the bar's, right under it.
    private var orderSummary: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.activity.name).font(SessionsTypography.rowTitleStrong)
                    if let whenLabel {
                        Text(whenLabel)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                Spacer(minLength: SessionsSpacing.sm)
                Text(creditsTotal ?? host.moneyOrFree(model.preview?.subtotal ?? model.basePrice))
                    .font(SessionsTypography.rowTitleStrong)
                    .monospacedDigit()
            }
            if let preview = model.preview, model.creditId == nil,
               preview.taxTotal > 0 || preview.tipTotal > 0 {
                Divider()
                ForEach(checkoutTaxRows(lines: preview.taxBreakdown ?? [], taxCents: preview.taxTotal, fallbackLabel: L10n.string("booking.tax"))) { row in
                    totalRow(row.label, row.cents)
                }
                if preview.tipTotal > 0 { totalRow(L10n.string("booking.tip"), preview.tipTotal) }
            }
            // The held gift card pays part or all of it: it is paying, not
            // changing the price, so it comes last.
            if model.giftCardCredit > 0 {
                Divider()
                SessionsSummaryRow(L10n.string("checkout.giftCard"), value: "−\(host.money(model.giftCardCredit))", emphasis: .adjustment)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsSpacing.md)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
    }

    private func totalRow(_ label: String, _ amount: Int, isTotal: Bool = false) -> some View {
        SessionsSummaryRow(
            label,
            value: host.moneyOrFree(amount),
            emphasis: isTotal ? .total : .adjustment
        )
    }

    /// The Pay with list beside a held gift card: each pass or membership
    /// that covers the booking, the gift card, then the card.
    private var paymentRows: [PaymentOptionRow<AppointmentBookingModel.Payment>] {
        let activity = model.activity
        var rows = model.creditOptions.map { option in
            PaymentOptionRow(
                value: AppointmentBookingModel.Payment.credit(option.id),
                method: .pass(businessName: activity.businessName, iconURL: activity.businessIconURL, membership: option.kind == .membership),
                primary: option.name,
                secondary: creditBalance(option, units: model.increments)
            )
        }
        rows.append(PaymentOptionRow(
            value: .heldGiftCard,
            method: .giftCard(businessName: activity.businessName, iconURL: activity.businessIconURL),
            primary: L10n.string("checkout.giftCard"),
            secondary: model.heldGiftCardDetail(money: host.money)
        ))
        rows.append(PaymentOptionRow(
            value: .card,
            method: .card(brand: model.isTestMode ? model.testCard.brand : nil),
            primary: L10n.string("payment.card")
        ))
        return rows
    }

    /// "Fri, Nov 27 · 10:30–11:15 AM" — the time the summary card books.
    private var whenLabel: String? {
        guard let slot = model.selectedSlot else { return nil }
        return "\(SessionsDateFormat.shortDay(slot.startAt)) · \(SessionsDateFormat.timeRange(start: slot.startAt, end: slot.endAt))"
    }

    /// What the booking costs on the pass picked: "1 credit", or nil when no
    /// pass is picked or it counts nothing down.
    private var creditsTotal: String? {
        guard let id = model.creditId,
              let option = model.creditOptions.first(where: { $0.id == id }) else { return nil }
        guard option.creditsRemaining != nil else { return L10n.string("booking.included") }
        let count = option.credits(for: model.increments)
        return L10n.string("booking.creditCount \(count)")
    }

    /// What paid, under "You're booked".
    private var paymentFact: String? {
        if let id = model.creditId, let option = model.creditOptions.first(where: { $0.id == id }) {
            return creditLabel(option, units: model.increments)
        }
        let total = model.preview?.total ?? (model.basePrice + (model.tipAmount ?? 0))
        // Nothing paid is not news under "You're booked".
        return total > 0 ? host.money(total) : nil
    }

    private func confirmation(requested: Bool) -> some View {
        AppointmentBookedView(
            activity: model.activity,
            slot: model.selectedSlot,
            requested: requested,
            payment: paymentFact,
            accountOffer: model.guestAccountOffer
        )
    }
}
