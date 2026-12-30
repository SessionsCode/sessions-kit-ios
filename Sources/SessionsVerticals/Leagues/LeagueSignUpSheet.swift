import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Enters a team or a free agent into a division — the web's
/// `PublicLeagueSheet`: pick the division, how you're joining, the team,
/// answer the league's registration blocks, then pay through `checkout`.
struct LeagueSignUpSheet: View {
    @Bindable var model: LeagueSignUpModel
    let onFinish: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    /// The itemized entry, which the bar grows into.
    @State private var showsSummary = false
    /// The top of the form, where the division picker is.
    private static let divisionPickerAnchor = "league.signUp.top"
    /// VoiceOver lands on the division picker after "Pick a different one",
    /// which takes itself (and the refusal) away as it hands the choice back.
    @AccessibilityFocusState private var divisionPickerFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if case .completed(let teamId, let divisionName) = model.phase {
                    LeagueSignUpConfirmation(
                        leagueName: model.detail.name,
                        divisionName: divisionName,
                        teamId: teamId,
                        onDone: {
                            onFinish()
                            dismiss()
                        }
                    )
                } else {
                    form
                }
            }
            .brandedSheetSurface(brand)
            // Headed by the Sign up button that opened it; the league beneath.
            .navigationTitle(L10n.string("league.signUp"))
            #if os(iOS)
            .navigationSubtitle(model.detail.name)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if model.phase == .editing {
                    SessionsCloseToolbarItem()
                }
            }
        }
        .interactiveDismissDisabled(model.phase == .submitting)
        // The gift cards the buyer holds at the league's business: the best
        // of them is offered first.
        .task { await model.loadHeldGiftCards() }
    }

    private var form: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                    // Up whenever the league has more than one division, so
                    // "Pick a different one" lands on the choice it hands back.
                    if model.showsDivisionPicker {
                        section(L10n.string("league.signUp.division")) {
                            // Every division, as on the web: one that can't take
                            // this entry stays in place, disabled and tagged.
                            ForEach(model.pickerDivisions) { division in
                                let unavailability = model.unavailability(division)
                                choiceRow(
                                    title: division.name,
                                    detail: L10n.teams(division.teamIds.count),
                                    selected: unavailability == nil && model.divisionId == division.id,
                                    unavailability: unavailability
                                ) {
                                    // A tagged row can't be chosen, from VoiceOver either.
                                    if unavailability == nil { model.divisionId = division.id }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityFocused($divisionPickerFocused)
                    }

                    if let division = model.division, division.acceptsTeams, division.acceptsIndividuals {
                        section(L10n.string("league.signUp.joiningAs")) {
                            Picker(L10n.string("league.signUp.joiningAs"), selection: $model.mode) {
                                Text(L10n.string("league.signUp.mode.team")).tag(LeagueSignUpModel.Mode.team)
                                Text(L10n.string("league.signUp.mode.individual")).tag(LeagueSignUpModel.Mode.individual)
                            }
                            .pickerStyle(.segmented)
                            if model.mode == .individual {
                                Text(L10n.string("league.signUp.individualHelp"))
                                    .font(SessionsTypography.caption)
                                    .foregroundStyle(Color.sessionsSubduedText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if model.mode == .team {
                        section(L10n.string("league.signUp.team")) {
                            ForEach(model.teamOptions) { team in
                                choiceRow(
                                    title: team.name,
                                    detail: L10n.players(team.playerCount),
                                    selected: model.teamChoice == .existing(team.id)
                                ) {
                                    model.teamChoice = .existing(team.id)
                                }
                            }
                            choiceRow(
                                title: L10n.string("league.signUp.newTeam"),
                                detail: nil,
                                selected: model.teamChoice == .new
                            ) {
                                model.teamChoice = .new
                            }
                            if model.teamChoice == .new {
                                TextField(L10n.string("league.signUp.teamName"), text: $model.newTeamName)
                                    .textFieldStyle(.roundedBorder)
                                    .submitLabel(.done)
                                TeamIconWell(
                                    icon: model.newTeamIcon,
                                    name: model.newTeamName.nilIfBlank ?? L10n.string("league.signUp.newTeam"),
                                    isUploading: model.isUploadingIcon,
                                    isDisabled: model.phase != .editing,
                                    onPicked: { await model.uploadNewTeamIcon($0) },
                                    onRemove: { model.newTeamIcon = nil }
                                )
                            }
                        }
                    }

                    if !model.form.visibleBlocks.isEmpty {
                        section(L10n.string("league.signUp.details")) {
                            RegistrationFormView(form: model.form, businessName: model.detail.businessName ?? "")
                        }
                    }

                    if let held = model.heldGiftCard {
                        // A gift card the buyer holds here leads the ways to pay,
                        // as on a product's checkout. Short of the price, it pays
                        // what it can and the card form for the rest sits under it.
                        CheckoutPaymentSection(
                            testMode: model.isTestMode,
                            testCard: $model.testCard,
                            cardSelected: model.funding == .card || model.giftCardRemainder > 0,
                            cardFormInOptions: true
                        ) {
                            PaymentOptionList(
                                rows: [
                                    PaymentOptionRow(
                                        value: LeagueSignUpModel.Funding.heldGiftCard,
                                        method: .giftCard(businessName: model.detail.businessName ?? "", iconURL: nil),
                                        primary: L10n.string("checkout.giftCard"),
                                        secondary: model.heldGiftCardDetail(money: host.money)
                                    ),
                                    PaymentOptionRow(
                                        value: LeagueSignUpModel.Funding.card,
                                        method: .card(brand: model.isTestMode ? model.testCard.brand : nil),
                                        primary: L10n.string("payment.card")
                                    ),
                                ],
                                selection: Binding(get: { model.funding }, set: { model.chooseFunding($0) })
                            ) { funding in
                                if funding == .card || model.giftCardRemainder > 0 {
                                    CardPaymentDetails(testMode: model.isTestMode, testCard: $model.testCard)
                                }
                            }
                            .id(held.id)
                        }
                        .disabled(model.phase != .editing)
                        .transition(.sessionsCollapse)
                    } else if let price = model.price, price > 0 {
                        CheckoutPaymentSection(testMode: model.isTestMode, testCard: $model.testCard)
                            .disabled(model.phase != .editing)
                            .transition(.sessionsCollapse)
                    }

                    if let error = model.error {
                        VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                            SessionsInlineError(error)
                            // The division was full or closed and another can
                            // take the entry: the web sheet's inline link.
                            if model.offersOtherDivision {
                                Button(L10n.string("league.signUp.pickDifferentDivision")) {
                                    model.pickDifferentDivision()
                                    withAnimation { scroller.scrollTo(Self.divisionPickerAnchor, anchor: .top) }
                                    divisionPickerFocused = true
                                }
                                // Read as the inline link the web sheet sets in
                                // the refusal: the brand's accent as ink, the
                                // error's size.
                                .buttonStyle(.plain)
                                .font(SessionsTypography.rowSubtitle.weight(.semibold))
                                .foregroundStyle(brand.accentTextColor)
                                // A thumb-sized target, as Android's
                                // `minimumInteractiveComponentSize`.
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                        }
                    }
                }
                .sessionsAnimation(value: model.error)
                .padding()
                .id(Self.divisionPickerAnchor)
            }
        }
        // Every checkout's bar: the total on one line over a full-width
        // Pay, the total raising what is being bought as a tray out of it.
        .sessionsSummaryTray(
            isPresented: $showsSummary,
            isEnabled: model.price != nil,
            isBusy: model.phase == .submitting && !host.isPresentingPayment,
            trayLabel: L10n.string("booking.orderSummary")
        ) {
            orderSummary
        } bar: {
            SessionsActionBar(showsHairline: !showsSummary && model.phase != .submitting) {
                if model.price != nil {
                    SessionsSummaryToggle(
                        // The league, over the division and how they join;
                        // Pay says the amount.
                        model.detail.name,
                        detail: entryDetail,
                        isPresented: $showsSummary,
                        accessibilityHint: L10n.string("booking.orderSummary.hint")
                    )
                }
            } action: {
                Button {
                    // The summary stays up while it is paid for, the progress
                    // line running along the bar.
                    Task { await model.submit() }
                } label: {
                    if let amount = payAmount {
                        let verb = L10n.string("checkout.pay", table: .products)
                        SessionsAmountButtonLabel(verb: verb, amount: amount, spokenLabel: "\(verb), \(amount)")
                    } else {
                        Text(L10n.string("league.signUp.confirm"))
                    }
                }
                .buttonStyle(.sessions(.primary, isLoading: model.phase == .submitting))
                .disabled(!model.canSubmit)
            }
        }
        // A refusal is said in the sheet under the summary: put it away so
        // the buyer reads it.
        .onChange(of: model.error) { _, error in
            if error != nil { showsSummary = false }
        }
    }

    /// What the card is charged, after a held gift card's share: nil when
    /// nothing is (free, or a gift card paying it all), when the button
    /// confirms instead.
    private var payAmount: String? {
        guard let price = model.price, price > 0 else { return nil }
        if model.funding == .heldGiftCard, model.heldGiftCard != nil {
            return model.giftCardRemainder > 0 ? host.money(model.giftCardRemainder) : nil
        }
        return host.money(price)
    }

    /// "Spring · Individual": the division and how they join.
    private var entryDetail: String? {
        let parts = [
            model.division?.name,
            L10n.string(model.mode == .team ? "league.signUp.mode.team" : "league.signUp.mode.individual"),
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What is being bought: the league, the division and how they join, at
    /// its price. The total is the bar's, right under it.
    private var orderSummary: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            entryLine
            // The held gift card pays part or all of it: it is paying, not
            // changing the price, so it sits under the entry.
            if let card = model.heldGiftCard, model.funding == .heldGiftCard, let price = model.price {
                Divider()
                SessionsSummaryRow(
                    L10n.string("checkout.giftCard"),
                    value: "−\(host.money(card.split(total: price).covered))",
                    emphasis: .adjustment
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SessionsSpacing.md)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
    }

    private var entryLine: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.detail.name).font(SessionsTypography.rowTitleStrong)
                Text([
                    model.division?.name,
                    L10n.string(model.mode == .team ? "league.signUp.mode.team" : "league.signUp.mode.individual"),
                ].compactMap { $0 }.joined(separator: " · "))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
            Spacer(minLength: SessionsSpacing.sm)
            Text(host.moneyOrFree(model.price ?? 0))
                .font(SessionsTypography.rowTitleStrong)
                .monospacedDigit()
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            Text(title)
                .font(SessionsTypography.rowTitleStrong)
                .fixedSize(horizontal: false, vertical: true)
            content()
        }
    }

    private func choiceRow(
        title: String,
        detail: String?,
        selected: Bool,
        unavailability: LeagueRegistrationState? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                // A button centres wrapped lines; a long division or team
                // name reads from the leading edge instead.
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(SessionsTypography.rowTitle).foregroundStyle(.primary)
                    if let detail {
                        Text(detail)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                // Dimmed when it can't be picked; the badge beside it stays
                // at full strength so "Full" / "Closed" reads, as on Android.
                .opacity(unavailability == nil ? 1 : 0.6)
                Spacer(minLength: SessionsSpacing.sm)
                if let unavailability {
                    // "Full" / "Closed" in place of the radio: the web sheet's
                    // disabled, tagged row.
                    LeagueStateBadge(state: unavailability)
                } else {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? brand.accentTextColor : Color.sessionsSubduedText)
                }
            }
            .sessionsCardSurface(padding: SessionsSpacing.md, cornerRadius: \.md)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous)
                        .stroke(brand.accentColor, lineWidth: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        // Not `.disabled`: a disabled plain button fades its whole label, the
        // badge too, and "Full" is the one word saying why. The row just takes
        // no taps, and VoiceOver reads it as text: "Recreational, 1 team, Full".
        .allowsHitTesting(unavailability == nil)
        .accessibilityRemoveTraits(unavailability == nil ? [] : .isButton)
    }
}

/// The entry landed. A team captain gets the invite link straight away — the
/// web's sheet ends on the same step.
struct LeagueSignUpConfirmation: View {
    let leagueName: String
    let divisionName: String?
    let teamId: ID?
    let onDone: () -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var team: TeamModel?
    /// Flips once the confirmation is on screen, for its success haptic.
    @State private var landed = false

    var body: some View {
        // The class booking's booked view: the entry as the done first step,
        // then what happens next on its rail — the confirmation, and inviting
        // the team, the one step left to a captain.
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BookingTimelineStep(systemImage: "checkmark", emphasized: true, continues: true) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("league.signUp.done.title"))
                            .font(SessionsTypography.sectionTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text([leagueName, divisionName].compactMap { $0 }.joined(separator: " · "))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                }
                .lead()
                BookingTimelineStep(systemImage: "envelope", continues: teamId != nil) {
                    HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                        Text(L10n.string("booking.next.confirmationSent"))
                            .font(SessionsTypography.rowTitleStrong)
                        Text(L10n.string("booking.next.today"))
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                    }
                    .accessibilityElement(children: .combine)
                }
                if teamId != nil {
                    BookingTimelineStep(systemImage: "person.badge.plus", continues: false) {
                        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                            Text(L10n.string("team.invite.title")).font(SessionsTypography.rowTitleStrong)
                            Text(L10n.string("team.invite.help"))
                                .font(SessionsTypography.caption)
                                .foregroundStyle(Color.sessionsSubduedText)
                            if let team {
                                TeamInviteButton(model: team)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .sensoryFeedback(.success, trigger: landed)
        .onAppear { landed = true }
        .toolbar {
            // Finished: Done's checkmark where iOS puts it, not a primary
            // button.
            SessionsConfirmToolbarItem(.done, action: onDone)
        }
        .task {
            if let teamId, team == nil { team = TeamModel(host: host, teamId: teamId) }
        }
    }
}
