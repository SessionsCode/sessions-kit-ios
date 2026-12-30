import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// A balance about to be paid through the pay sheet: the order and the
/// collection as it was read when Pay was tapped.
struct BalancePayTarget: Identifiable {
    let purchaseId: ID
    let publishableKey: String?
    let collection: BalancePayment.Collection

    var id: ID { purchaseId }
}

/// Paying a balance with a gift card first — the web pay page's payment sheet.
///
/// The ladder reads from the settlement preview, which is read-only on the
/// server: applying and removing a code debits nothing and mints nothing. Only
/// the primary button collects, with the applied code, so a card that covers
/// it all settles with no Stripe leg, and one that covers part takes its share
/// off the charge for the rest.
///
/// Offered where the business sells gift cards, and at a business in test
/// mode, whose Payment section offers the test cards; anywhere else Pay goes
/// straight to Stripe, whose sheet already names the amount.
struct BalancePaySheet: View {
    let payment: BalancePayment
    let onFinished: (BalancePayment.Outcome) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @Environment(AccountHost.self) private var host
    @State private var collection: BalancePayment.Collection
    @State private var preview: BalancePayment.Preview?
    @State private var addingGiftCard = false
    @State private var code = ""
    @State private var appliedCode: String?
    @State private var codeError: String?
    @State private var applying = false
    @State private var error: String?
    @State private var testCard: TestCard = .success
    /// The code of a gift card the buyer holds here, applied for them when
    /// the sheet opened: shown by its last four only.
    @State private var heldCode: String?
    /// The buyer removed the held card: it isn't applied again.
    @State private var heldDeclined = false
    /// The balance's lines, which the bar grows into.
    @State private var showsSummary = false
    private let purchaseId: ID
    private let publishableKey: String?

    init(target: BalancePayTarget, payment: BalancePayment, onFinished: @escaping (BalancePayment.Outcome) -> Void) {
        self.payment = payment
        self.onFinished = onFinished
        self.purchaseId = target.purchaseId
        self.publishableKey = target.publishableKey
        _collection = State(initialValue: target.collection)
    }

    private func money(_ cents: Int) -> String {
        PurchaseReceiptSection.money(cents, currency: collection.currency)
    }

    private var balance: Int { preview?.balanceCents ?? collection.amountCents }
    private var credit: Int { appliedCode == nil ? 0 : (preview?.giftCardCreditCents ?? 0) }
    private var amountDue: Int { max(balance - credit, 0) }
    private var coversAll: Bool { appliedCode != nil && preview?.coversFullBalance == true }
    private var isTestMode: Bool { TestCard.isTestMode(publishableKey: collection.stripePublishableKey ?? publishableKey) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if !coversAll, amountDue > 0 {
                        CheckoutPaymentSection(
                            testMode: isTestMode,
                            testCard: $testCard,
                            cardExtra: collection.businessSellsGiftCards ? AnyView(giftCard) : nil
                        )
                        .disabled(payment.isPaying)
                        .transition(.sessionsCollapse)
                    }
                    // A card that covers it all takes the card's row away;
                    // the applied card stays in its place, removable.
                    if coversAll, collection.businessSellsGiftCards {
                        giftCard
                            .transition(.sessionsCollapse)
                    }
                    if coversAll {
                        Text(L10n.string("balance.coversAll", table: .commerce))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.sessionsCollapse)
                    }
                    if let error {
                        SessionsInlineError(error)
                    }
                }
                .padding()
                .sessionsAnimation(value: appliedCode)
                .sessionsAnimation(value: coversAll)
                .sessionsAnimation(value: error)
            }
            .brandedSheetSurface(brand)
            // Every checkout's bar: what is left to pay on one line over a
            // full-width Pay, raising the balance's lines as a tray.
            .sessionsSummaryTray(
                isPresented: $showsSummary,
                isBusy: payment.isPaying && !payment.isPresentingPayment,
                trayLabel: L10n.string("booking.orderSummary")
            ) {
                ladder
            } bar: {
                SessionsActionBar(showsHairline: !showsSummary && !payment.isPaying) {
                    SessionsSummaryToggle(
                        // What is owed for, as the web's bar names it; Pay
                        // says the amount.
                        collection.activityName.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
                            ?? L10n.string("balance.total", table: .commerce),
                        // A gift card's share, under it, so Pay's figure
                        // explains itself.
                        detail: credit > 0 ? "\(L10n.string("balance.giftCard", table: .commerce)) −\(money(credit))" : nil,
                        isPresented: $showsSummary,
                        accessibilityHint: L10n.string("booking.orderSummary.hint")
                    )
                } action: {
                    Button {
                        // The lines stay up while it is paid, the progress
                        // line running along the bar.
                        Task { await pay() }
                    } label: {
                        if coversAll {
                            Text(L10n.string("balance.settleWithGiftCard", table: .commerce))
                        } else {
                            let verb = L10n.string("checkout.pay", table: .products)
                            SessionsAmountButtonLabel(verb: verb, amount: money(amountDue), spokenLabel: "\(verb), \(money(amountDue))")
                        }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: payment.isPaying))
                    .disabled(payment.isPaying || applying)
                }
            }
            .onChange(of: error) { _, error in
                if error != nil { showsSummary = false }
            }
            // A gift card the buyer holds here pays first, applied through
            // the same preview a typed code takes.
            .task { await applyHeldGiftCard() }
            .navigationTitle(L10n.string("balance.sheetTitle", table: .commerce))
            .accountInlineTitle()
            .toolbar {
                SessionsCloseToolbarItem(isEnabled: !payment.isPaying)
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(payment.isPaying)
    }

    /// Outstanding balance and the gift card's share. What is left to pay is
    /// the bar's, right under it: never said twice.
    private var ladder: some View {
        VStack(spacing: 0) {
            row(L10n.string("balance.outstanding", table: .commerce), money(balance), strong: credit == 0)
            if credit > 0 {
                row(L10n.string("balance.giftCard", table: .commerce), "−\(money(credit))", subdued: true)
                    .transition(.sessionsCollapse)
            }
        }
        .sessionsCardSurface(padding: 0)
        .sessionsAnimation(value: credit)
    }

    /// The gift card in the card's row: a Gift card pill opening its sheet,
    /// then, once applied, its row with what it covers.
    private var giftCard: some View {
        CheckoutCodesEntry(
            offered: [.giftCard],
            applied: appliedCode.map { [AppliedCheckoutCode(kind: .giftCard, code: $0, amount: credit > 0 ? money(credit) : nil)] } ?? [],
            isDisabled: payment.isPaying || applying,
            isAdding: addingGiftCard,
            add: { _ in addingGiftCard = true },
            remove: { _ in remove() }
        )
        .sheet(isPresented: $addingGiftCard) {
            CheckoutCodeSheet(
                kind: .giftCard,
                // Typing again takes back the last refusal's message.
                text: Binding(get: { code }, set: { typed in
                    if typed != code { codeError = nil }
                    code = typed
                }),
                error: codeError,
                isApplying: applying
            ) {
                await apply()
                return appliedCode != nil
            }
        }
    }

    private func row(_ label: String, _ value: String, subdued: Bool = false, strong: Bool = false) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(subdued ? Color.sessionsSubduedText : brand.surfacePrimaryText)
            Spacer(minLength: SessionsSpacing.sm)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(subdued ? Color.sessionsSubduedText : brand.surfacePrimaryText)
        }
        .font(strong ? SessionsTypography.rowTitleStrong : SessionsTypography.rowSubtitle)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
    }

    /// Prices the typed code. A refused code leaves the ladder as it was.
    private func apply() async {
        guard let typed = code.nilIfBlank, !applying else { return }
        applying = true
        codeError = nil
        defer { applying = false }
        do {
            guard let priced = try await payment.preview(purchaseId, giftCardCode: typed) else {
                codeError = L10n.string("balance.failed", table: .account)
                return
            }
            if let first = priced.errors.first {
                codeError = first.message
                return
            }
            preview = priced
            appliedCode = priced.giftCardCode ?? typed
            code = ""
        } catch {
            if !error.isCancellation { codeError = error.sessionsFriendlyMessage }
        }
    }

    /// Applies the best gift card the buyer holds at this business, once,
    /// while nothing else is applied: priced through the settlement preview,
    /// so the ladder shows its credit. A refused one is left unapplied.
    private func applyHeldGiftCard() async {
        guard collection.businessSellsGiftCards, appliedCode == nil, !heldDeclined, heldCode == nil else { return }
        let cards = await host.heldGiftCards(named: collection.businessName)
        guard let card = HeldGiftCard.preferred(cards, total: collection.amountCents),
              appliedCode == nil, !heldDeclined,
              let priced = try? await payment.preview(purchaseId, giftCardCode: card.code),
              priced.errors.isEmpty, priced.giftCardCreditCents > 0,
              appliedCode == nil, !heldDeclined
        else { return }
        let code = priced.giftCardCode ?? card.code
        heldCode = code
        preview = priced
        appliedCode = code
    }

    private func remove() {
        if appliedCode != nil, appliedCode == heldCode { heldDeclined = true }
        appliedCode = nil
        codeError = nil
        preview = nil
    }

    private func pay() async {
        error = nil
        codeError = nil
        let outcome = await payment.pay(
            purchaseId: purchaseId,
            publishableKey: publishableKey,
            giftCardCode: appliedCode,
            expectedAmount: collection.amountCents,
            expectedCharge: coversAll ? nil : amountDue,
            testCard: testCard
        )
        switch outcome {
        case .unchanged:
            // Stay up: a refused code goes under its field, anything else here.
            if let message = payment.giftCardError {
                // Back in its sheet, as typed, with the reason under it.
                code = appliedCode ?? code
                codeError = message
                appliedCode = nil
                preview = nil
                addingGiftCard = true
            } else if let notice = payment.notice, notice.tone == .critical {
                error = notice.message
                payment.notice = nil
            }
        case .changed:
            // What is owed moved under the buyer: show the new amount, re-priced
            // against the same card, and let them pay again.
            error = payment.notice?.message
            payment.notice = nil
            if let fresh = await payment.collection(purchaseId) { collection = fresh }
            preview = nil
            if let appliedCode, let repriced = try? await payment.preview(purchaseId, giftCardCode: appliedCode),
               repriced.errors.isEmpty {
                preview = repriced
            } else {
                appliedCode = nil
            }
        case .settled, .confirming, .refused:
            dismiss()
            onFinished(outcome)
        }
    }
}
