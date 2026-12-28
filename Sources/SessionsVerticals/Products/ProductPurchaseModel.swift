import Foundation
import Observation
import SessionsGraphQL
import SessionsModels

/// The business a product is bought from — what its sheet needs beyond the
/// product itself.
public struct ProductSeller: Sendable, Hashable {
    public let name: String
    /// The business's own time zone, for the terms' dates.
    public let timeZone: TimeZone
    /// Whether a signed-out viewer can buy here as a guest.
    public let guestCheckout: GuestCheckoutPolicy
    /// The ISO currency the business charges in (`localization.currency`).
    public let currencyCode: String
    /// Whether checkout adds sales tax on top of its prices
    /// (`taxAddedAtCheckout`), so a list price reads "+ tax".
    public let taxAddedAtCheckout: Bool
    /// The business's icon, drawn bare as the mark on its product cards.
    public var iconURL: URL?
    /// The business's id, for the gift cards the buyer holds there. Nil
    /// leaves them unread, and the card the only way to pay.
    public var businessId: ID?
    /// Whether the business has discount codes and gift cards
    /// (`hasDiscounts`, `hasGiftCards`): checkout offers a pill only for a
    /// kind it has. True when unknown, so a caller that hasn't asked still
    /// offers both.
    public var hasDiscounts: Bool
    public var hasGiftCards: Bool
    public init(
        name: String,
        timeZone: TimeZone = .current,
        guestCheckout: GuestCheckoutPolicy = .disabled,
        currencyCode: String = "CAD",
        taxAddedAtCheckout: Bool = false,
        iconURL: URL? = nil,
        businessId: ID? = nil,
        hasDiscounts: Bool = true,
        hasGiftCards: Bool = true
    ) {
        self.iconURL = iconURL
        self.businessId = businessId
        self.hasDiscounts = hasDiscounts
        self.hasGiftCards = hasGiftCards
        self.name = name
        self.timeZone = timeZone
        self.guestCheckout = guestCheckout
        self.currencyCode = currencyCode
        self.taxAddedAtCheckout = taxAddedAtCheckout
    }

    /// "+ tax" after this product's list price, when checkout adds tax to
    /// it — the web's `detailPriceTaxNote`. Never for a free product, nor a
    /// gift card, which is taxed when it's spent rather than bought.
    public func taxNote(for product: ProductOffer) -> String? {
        guard taxAddedAtCheckout, product.effectivePrice > 0, product.kind != .giftCard else { return nil }
        return L10n.string("sessionPrice.plusTax")
    }

    /// Formats subunits in the business's currency.
    public func money(_ subunits: Int) -> String {
        Money.format(subunits, currencyCode: currencyCode)
    }

    /// Formats subunits, reading zero as "Free".
    public func moneyOrFree(_ subunits: Int) -> String {
        subunits == 0 ? L10n.string("common.free") : money(subunits)
    }

    /// A product's price as the product surfaces say it (its sheet, card and
    /// price line, and the price board): a whole amount drops its cents
    /// ("$149", "$12.50"), as the web's `shopPrice`. Checkout's totals and
    /// computed amounts keep theirs (``money(_:)``).
    public func listPrice(_ subunits: Int) -> String {
        Money.format(subunits, currencyCode: currencyCode, precision: .trimmed)
    }

    /// ``listPrice(_:)``, reading zero as "Free".
    public func listPriceOrFree(_ subunits: Int) -> String {
        subunits == 0 ? L10n.string("common.free") : listPrice(subunits)
    }

    /// Whether this product can be bought as a guest here: a gift card or
    /// physical product at a business that takes guests. A pass or membership
    /// always attaches to an account, and the server refuses it for a guest.
    public func guestCheckout(for product: ProductOffer) -> GuestCheckoutPolicy {
        ProductCheckoutGate.guestCheckout(for: product.kind, business: guestCheckout)
    }
}

/// How a viewer buys from the product sheet. The sheet opens for anyone — the
/// price and terms are for reading before deciding — and only Buy asks a
/// signed-out viewer who needs an account to sign in, the web's detail-sheet
/// gate.
public enum ProductCheckoutGate: Equatable, Sendable {
    /// Signed in: the full checkout.
    case account
    /// Signed out, and the product and business take guests: name and email.
    case guest
    /// Signed out, and a pass or membership (or guests are off): Buy signs in.
    case signIn

    public static func resolve(isSignedIn: Bool, guestCheckout: GuestCheckoutPolicy) -> Self {
        if isSignedIn { return .account }
        return guestCheckout.enabled ? .guest : .signIn
    }

    /// Whether this kind of product can be bought as a guest: a gift card or
    /// physical product at a business that takes guests.
    public static func guestCheckout(for kind: ProductOffer.Kind, business: GuestCheckoutPolicy) -> GuestCheckoutPolicy {
        kind == .giftCard || kind == .physical ? business : .disabled
    }
}

/// Whether a gift goes out with the order or on a date the buyer picks.
public enum GiftSendTiming: Hashable, Sendable {
    case now
    case scheduled
}

/// Drives one product's purchase sheet: its purchase-page blocks, the gift
/// recipient, codes, the recurring-charge consent, a guest's details, and the
/// `checkout` → Stripe → `completePurchase` round trip. The native port of the
/// web's `PublicPurchaseModel`.
@MainActor
@Observable
public final class ProductPurchaseModel {
    public enum Phase: Equatable {
        case editing
        case submitting
        case completed
    }

    public let product: ProductOffer
    public let seller: ProductSeller
    public let blocks: PurchaseBlockResponses

    /// What's typed in the code sheets; nothing is sent until it applies.
    /// Typing again takes back the last refusal's message.
    public var discountCode = "" {
        didSet { if discountCode != oldValue { discountCodeError = nil } }
    }
    public var giftCardCode = "" {
        didSet { if giftCardCode != oldValue { giftCardCodeError = nil } }
    }
    /// The codes the preview accepted, which checkout carries.
    public private(set) var appliedDiscountCode: String?
    public private(set) var appliedGiftCardCode: String?
    /// The code that just applied and is still to take VoiceOver's focus,
    /// kept here rather than in the codes' view: one that covers the whole
    /// price takes the card's row away, and the code moves to where the card
    /// was (`CheckoutCodesEntry`).
    var codeAwaitingFocus: CheckoutCodeKind?
    public private(set) var discountCodeError: String?
    public private(set) var giftCardCodeError: String?
    public private(set) var isApplyingCode = false
    /// The server's price for the basket; nil until the first preview lands
    /// (the sheet shows the product's own price until then).
    public private(set) var preview: ProductCheckoutPreview?
    private var previewVersion = 0
    /// A preview has run to the end, priced or not: a failed or refused one
    /// leaves `preview` nil for good, and the list price "+ tax" stands.
    private var previewSettled = false

    /// True while the business adds tax at checkout and the server hasn't
    /// priced the basket yet. The bar's total is then a stand-in of the
    /// same shape ("$149.00/month"), drawn as a placeholder of its size, so
    /// the buyer never reads "$149/month + tax" only for it to turn into
    /// "$168.37/month" a moment later (the web and the embed hold it too).
    public var isPricingTax: Bool {
        preview == nil && !previewSettled
            && seller.taxNote(for: product) != nil
            && gate != .signIn && !product.isFirstTimeOnly
    }
    /// The recurring-charge toggle, for a membership that carries no
    /// acknowledgement block of its own to stand in for it.
    public var recurringConsent = false
    public var isGift: Bool {
        didSet { blocks.renews = !isGiftedMembership }
    }
    /// A membership bought as a gift is one prepaid period that never renews,
    /// as on the web: no renewal consent, and a note saying so instead.
    public var isGiftedMembership: Bool { product.isRecurring && isGift }
    public var recipientName = ""
    public var recipientEmail = ""
    public var giftMessage = ""
    /// Send now, or on a date the buyer picks — the web's "Send now" /
    /// "Schedule" choice.
    public var giftSendTiming: GiftSendTiming = .now
    /// When a scheduled gift goes out, on this device's clock. Starts at 9:00
    /// tomorrow, the web's default time.
    public var giftSendAt: Date
    /// Optional: the name the buyer appears under on the alias boards of the
    /// challenges this pass or membership signs them up for.
    public var leaderboardAlias = ""
    public private(set) var guest: GuestBuyer?

    public private(set) var phase: Phase = .editing
    public private(set) var error: String?
    /// What the purchase came to, once it completed: the amount charged, the
    /// card it went on when this checkout knows it (the test card it
    /// confirmed with; Stripe's own sheet reports none back), and the order's
    /// confirmation code once the server has said it.
    public private(set) var completed: CompletedProductPurchase?
    /// The Sessions account offered on the bought view, to a buyer who paid
    /// as a guest: snapshotted as the purchase lands, so it keeps the address
    /// they paid with. Nil for a signed-in purchase.
    public private(set) var guestAccountOffer: GuestAccountOffer?
    /// The confirmation code the order was minted with.
    private var mintedCode: String?
    /// A purchase whose card was charged but whose fulfilment failed: a retry
    /// only completes it, never mints (and charges) again.
    private var paidPurchase: ID?

    private let host: VerticalsHost

    public init(host: VerticalsHost, product: ProductOffer, seller: ProductSeller) {
        self.host = host
        self.product = product
        self.seller = seller
        self.blocks = PurchaseBlockResponses(blocks: product.purchaseBlocks)
        self.giftSendAt = Self.defaultGiftSendAt()
        // A guest can't be the gifter — there is no account to attach the gift
        // to — so they start (and stay) on a self-purchase, as on the web.
        let signedIn = host.isSignedIn
        self.isGift = signedIn && Self.opensAsGift(product)
        self.blocks.renews = !(product.isRecurring && isGift)
        let policy = seller.guestCheckout(for: product)
        self.guest = policy.enabled ? GuestBuyer(siteKey: policy.siteKey) : nil
    }

    /// A gift card opens on "As a gift" where gifting is optional, and a
    /// product that must be gifted always does.
    private static func opensAsGift(_ product: ProductOffer) -> Bool {
        product.gifting == .required || (product.kind == .giftCard && product.gifting == .optional)
    }

    /// The viewer signed in from Buy: the sheet now shows the account's
    /// checkout, gift choice included.
    public func viewerSignedIn() {
        if Self.opensAsGift(product) { isGift = true }
    }

    /// Buying as a guest: signed out, at a business and product that take them.
    public var checksOutAsGuest: Bool { !host.isSignedIn && guest != nil }

    /// Whether the bought view offers the buyer their Sessions account: they
    /// paid as a guest, and are still signed out.
    public var showsCreateAccountOffer: Bool {
        phase == .completed && guestAccountOffer?.isShown == true
    }

    /// The For me / As a gift choice: shown to a signed-in buyer when gifting
    /// is optional.
    public var showsGiftChoice: Bool { host.isSignedIn && product.gifting == .optional }
    /// Offer a leaderboard name when the product signs its buyer up for a
    /// challenge whose board shows the names members choose — and the line is
    /// theirs: a gift signs nobody up.
    public var showsLeaderboardAlias: Bool {
        !isGift && product.challenges.contains { $0.asksForAlias }
    }

    /// The alias-board challenge's name, when there is exactly one, for the
    /// field's help line.
    public var aliasChallengeName: String? {
        let boards = product.challenges.filter(\.asksForAlias)
        return boards.count == 1 ? boards[0].name : nil
    }

    /// Gift cards take no discount or gift-card code, as on the web.
    /// Gift cards take no code, and nor does an intro offer this buyer can't
    /// buy (there's nothing to apply one to).
    public var showsCodes: Bool { product.kind != .giftCard && !product.isFirstTimeOnly }
    /// "As a gift" leads for a gift card, "For me" for everything else.
    public var giftChoiceFirst: Bool { product.kind == .giftCard }
    public var showsRecurringToggle: Bool {
        product.isRecurring && !isGiftedMembership && !blocks.carriesRenewalConsent
    }

    /// Who is buying: a signed-in account, a guest, or a viewer Buy will ask
    /// to sign in first.
    public var gate: ProductCheckoutGate {
        .resolve(isSignedIn: host.isSignedIn, guestCheckout: seller.guestCheckout(for: product))
    }

    var giftComplete: Bool {
        !recipientName.trimmingCharacters(in: .whitespaces).isEmpty
            && recipientEmail.trimmingCharacters(in: .whitespaces).contains("@")
    }

    /// Why Pay / Subscribe is off, when the buyer can fix it: the required
    /// items (a contract, a signature, the renewal consent), the gift's
    /// recipient, or a guest's details. Said on the bar's line beside the
    /// button, as the web, the embeds and Android say it; nil while the button
    /// is live or busy.
    public var submitBlockedReason: String? {
        guard phase == .editing, !product.isUnavailable, gate != .signIn else { return nil }
        if !blocks.allRequiredSatisfied || (showsRecurringToggle && !recurringConsent) {
            return L10n.string("checkout.blocked.requiredItems", table: .products)
        }
        if isGift && !giftComplete {
            return L10n.string("checkout.blocked.giftRecipient", table: .products)
        }
        if !host.isSignedIn && guest?.isComplete != true {
            return L10n.string("checkout.blocked.buyerDetails", table: .products)
        }
        return nil
    }

    public var canSubmit: Bool {
        guard phase == .editing, !product.isUnavailable else { return false }
        // Buy only asks for the sign-in; the rest is checked once it's done.
        if gate == .signIn { return true }
        if !blocks.allRequiredSatisfied { return false }
        if showsRecurringToggle && !recurringConsent { return false }
        if isGift && !giftComplete { return false }
        if !host.isSignedIn && guest?.isComplete != true { return false }
        return true
    }

    /// What the server needs to accept a membership: the buyer's yes, which
    /// the required blocks (the billing consent among them) or the toggle
    /// stand for — the web sends `allRequiredSatisfied` the same way.
    private var recurringConsentAccepted: Bool? {
        guard product.isRecurring, !isGiftedMembership else { return nil }
        return showsRecurringToggle ? recurringConsent : blocks.allRequiredSatisfied
    }

    var giftInput: ProductPurchaseGiftInput? {
        guard isGift else { return nil }
        return ProductPurchaseGiftInput(
            recipientName: recipientName.trimmingCharacters(in: .whitespaces),
            recipientEmail: recipientEmail.trimmingCharacters(in: .whitespaces),
            message: giftMessage.nilIfBlank,
            scheduledSendAt: giftSendTiming == .scheduled ? Self.instant(giftSendAt) : nil
        )
    }

    /// When a gift can be scheduled: from now to a year ahead, the window the
    /// server accepts.
    public var giftSendRange: ClosedRange<Date> {
        let now = Date()
        return now...now.addingTimeInterval(365 * 24 * 60 * 60)
    }

    /// 9:00 tomorrow, on this device's calendar.
    static func defaultGiftSendAt(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// The picked moment as an ISO 8601 instant in UTC — never a bare local
    /// time, which the server would read as UTC and send hours off.
    nonisolated static func instant(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    // MARK: - A gift card the buyer holds

    /// How the buyer pays: a gift card they hold here (the card takes what
    /// its balance leaves), or their card.
    public enum Funding: Hashable, Sendable {
        case heldGiftCard
        case card
    }

    /// The buyer's gift cards here with a balance left, oldest first.
    public internal(set) var heldGiftCards: [HeldGiftCard] = []
    /// The buyer's pick; nil until they make one.
    private var fundingChoice: Funding?

    /// Reads the gift cards the buyer holds here, then re-prices with the
    /// one that pays.
    public func loadHeldGiftCards() async {
        heldGiftCards = await host.heldGiftCards(at: seller.businessId)
        await refreshPreview()
    }

    /// What the order comes to before any gift card: the preview's total,
    /// or the price until one has priced it.
    private var totalBeforeGiftCard: Int { preview?.total ?? product.effectivePrice }

    /// The gift card the buyer holds here that this purchase offers as a way
    /// to pay, or nil: signed out, none held, a gift card or an intro offer
    /// the codes don't apply to either (one gift card never pays for
    /// another), or nothing to pay.
    public var heldGiftCard: HeldGiftCard? {
        guard host.isSignedIn, showsCodes, !product.isUnavailable, totalBeforeGiftCard > 0 else { return nil }
        return HeldGiftCard.preferred(heldGiftCards, total: totalBeforeGiftCard)
    }

    /// How the buyer pays right now. A held gift card leads, chosen until
    /// they pick their card or type a gift card code (one order spends one
    /// gift card).
    public var funding: Funding {
        guard heldGiftCard != nil else { return .card }
        return fundingChoice ?? (appliedGiftCardCode == nil ? .heldGiftCard : .card)
    }

    /// The gift card code the order spends: the typed one, or the held card's
    /// while it is the way to pay.
    var checkoutGiftCardCode: String? {
        appliedGiftCardCode ?? (funding == .heldGiftCard ? heldGiftCard?.code : nil)
    }

    /// The Payment section shows: something is due on a card, or a held gift
    /// card pays (its row stays, chosen, so the buyer can pick their card).
    public var showsPayment: Bool { paysByCard || heldGiftCard != nil }

    /// The held gift card's row line: its balance when it covers the total,
    /// else what it pays and what the card takes.
    public var heldGiftCardDetail: String? {
        guard let card = heldGiftCard else { return nil }
        let split = card.split(total: totalBeforeGiftCard)
        let last4 = card.last4 ?? ""
        if split.remainder > 0 {
            return L10n.format("checkout.heldGiftCard.split %@ %@ %@", table: .products, last4, seller.money(split.covered), seller.money(split.remainder))
        }
        return L10n.format("checkout.heldGiftCard.balance %@ %@", table: .products, last4, seller.money(card.balance))
    }

    /// Pay with the held gift card: a typed gift card code is set aside.
    public func chooseFunding(_ funding: Funding) async {
        guard funding != self.funding else { return }
        fundingChoice = funding
        if funding == .heldGiftCard {
            appliedGiftCardCode = nil
            giftCardCodeError = nil
        }
        await refreshPreview()
    }

    /// The checkout variables, exactly as `submit` sends them.
    var checkoutInput: CheckoutInput {
        CheckoutInput(
            items: [CheckoutItemInput(product: ProductItemInput(
                id: product.id,
                gift: giftInput,
                leaderboardAlias: showsLeaderboardAlias ? leaderboardAlias.nilIfBlank : nil
            ))],
            formData: blocks.formData(),
            discountCode: showsCodes ? appliedDiscountCode : nil,
            giftCardCode: showsCodes ? checkoutGiftCardCode : nil,
            // The quote the buyer read, so they're charged the tax they saw.
            taxCalculationId: preview?.taxCalculationId,
            buyer: checksOutAsGuest ? guest?.input : nil,
            recurringConsentAccepted: recurringConsentAccepted,
            attribution: AttributionStore.shared.input()
        )
    }

    /// The preview's variables: the same basket, without what only the mint
    /// takes (block answers stamp an "accepted at", the challenge token is
    /// single use).
    private func previewInput(discountCode: String?, giftCardCode: String?) -> CheckoutInput {
        CheckoutInput(
            items: [CheckoutItemInput(product: ProductItemInput(id: product.id, gift: giftInput))],
            discountCode: showsCodes ? discountCode : nil,
            giftCardCode: showsCodes ? giftCardCode : nil,
            buyer: checksOutAsGuest ? guest?.previewInput : nil
        )
    }

    /// What Buy charges: the previewed amount due, else the product's price.
    public var amountDue: Int { preview?.amountDue ?? product.effectivePrice }

    /// Whether the sheet says Buy / Subscribe goes on to a card (its Payment
    /// section): something is due once the server has priced the basket. Not
    /// before, so a code that covers it all never shows the section only to
    /// take it away. Android's `showsCardPayment` is the same rule.
    public var paysByCard: Bool {
        Self.paysByCard(soldOut: product.isUnavailable, previewedAmountDue: preview?.amountDue)
    }

    /// The business takes payments in test mode (every demo business): the
    /// Payment section offers test cards instead of a card form.
    public var isTestMode: Bool { TestCard.isTestMode(publishableKey: product.stripePublishableKey) }

    /// The test card Buy pays with in test mode.
    public var testCard: TestCard = .success

    nonisolated static func paysByCard(soldOut: Bool, previewedAmountDue: Int?) -> Bool {
        guard !soldOut, let due = previewedAmountDue else { return false }
        return due > 0
    }

    // MARK: - Preview and codes

    private enum PreviewResult {
        case priced(PreviewProductCheckoutQuery.Data.Preview)
        case failed(String)
    }

    private func runPreview(discountCode: String?, giftCardCode: String?) async -> PreviewResult {
        do {
            let result = try await host.client.run(PreviewProductCheckoutQuery(
                variables: previewInput(discountCode: discountCode, giftCardCode: giftCardCode)
            ))
            return .priced(result.previewCheckout)
        } catch {
            return .failed(error.sessionsFriendlyMessage)
        }
    }

    /// Re-prices the basket with the applied codes. A preview the server
    /// refused prices nothing — it answers an invalid basket (a gift whose
    /// recipient is still blank) with zeros — so it leaves the last quote in
    /// place, as the web does; the mint reprices and reports what is wrong.
    public func refreshPreview() async {
        // Nothing to price for an intro offer the viewer can't buy.
        guard gate != .signIn, !product.isFirstTimeOnly else { return }
        previewVersion += 1
        let version = previewVersion
        let discount = appliedDiscountCode
        let giftCard = checkoutGiftCardCode
        let result = await runPreview(discountCode: discount, giftCardCode: giftCard)
        guard version == previewVersion, discount == appliedDiscountCode, giftCard == checkoutGiftCardCode else { return }
        previewSettled = true
        if case .priced(let priced) = result, priced.errors.isEmpty {
            preview = priced.snapshot
        }
    }

    /// Tries the typed discount code; it sticks only when the server credits it.
    public func applyDiscountCode() async {
        guard let candidate = discountCode.nilIfBlank, !isApplyingCode else { return }
        isApplyingCode = true
        discountCodeError = nil
        defer { isApplyingCode = false }
        previewVersion += 1
        switch await runPreview(discountCode: candidate, giftCardCode: checkoutGiftCardCode) {
        case .priced(let priced) where priced.snapshot.discountApplied:
            appliedDiscountCode = candidate
            codeAwaitingFocus = .discount
            discountCode = ""
            preview = priced.snapshot
        case .priced(let priced):
            discountCodeError = priced.message(for: "discountCode") ?? L10n.string("checkout.discountCode.invalid")
        case .failed(let message):
            discountCodeError = message
        }
    }

    /// Tries the typed gift-card code; it sticks only when it covers something.
    public func applyGiftCardCode() async {
        guard let candidate = giftCardCode.nilIfBlank, !isApplyingCode else { return }
        isApplyingCode = true
        giftCardCodeError = nil
        defer { isApplyingCode = false }
        previewVersion += 1
        switch await runPreview(discountCode: appliedDiscountCode, giftCardCode: candidate) {
        case .priced(let priced) where priced.snapshot.giftCard > 0:
            appliedGiftCardCode = candidate
            codeAwaitingFocus = .giftCard
            // The typed card replaces a held one that was paying.
            if fundingChoice == .heldGiftCard { fundingChoice = .card }
            giftCardCode = ""
            preview = priced.snapshot
        case .priced(let priced):
            giftCardCodeError = priced.message(for: "giftCardCode") ?? L10n.string("checkout.giftCardCode.invalid")
        case .failed(let message):
            giftCardCodeError = message
        }
    }

    public func removeDiscountCode() async {
        appliedDiscountCode = nil
        discountCodeError = nil
        await refreshPreview()
    }

    public func removeGiftCardCode() async {
        appliedGiftCardCode = nil
        giftCardCodeError = nil
        await refreshPreview()
    }

    public func submit() async {
        guard canSubmit, gate != .signIn else { return }
        // Backstop for a viewer who signed out underneath the sheet at a
        // business that doesn't take guests.
        guard host.isSignedIn || checksOutAsGuest else { return }
        phase = .submitting
        error = nil
        let asGuest = checksOutAsGuest
        let outcome = await CheckoutRunner.run(
            host: host,
            publishableKey: product.stripePublishableKey,
            paidPurchase: paidPurchase,
            testCard: testCard,
            mint: ProductCheckoutMutation(variables: checkoutInput),
            mintPayload: { data in
                // The order's code, for the bought view's quiet line.
                if let code = data.checkout.purchase?.confirmationCode?.nilIfBlank { mintedCode = code }
                return data.checkout
            },
            complete: { CompleteSessionPurchaseMutation(variables: .init(purchase: $0)) },
            completePayload: \.completePurchase
        )
        switch outcome {
        case .completed:
            paidPurchase = nil
            completed = CompletedProductPurchase(
                amount: amountDue,
                total: preview?.total ?? product.effectivePrice,
                cardBrand: isTestMode && paysByCard ? testCard.brand : nil,
                cardLast4: isTestMode && paysByCard ? testCard.last4 : nil,
                confirmationCode: mintedCode,
                wasGift: isGift
            )
            guestAccountOffer = asGuest
                ? GuestAccountOffer.make(
                    host: host,
                    buyer: guest?.input,
                    businessName: seller.name,
                    businessIconURL: seller.iconURL,
                    context: .purchase
                )
                : nil
            phase = .completed
        case .canceled:
            // The challenge token was spent on the order Stripe was presented
            // for; a retry needs a fresh one.
            if asGuest { guest?.resetChallenge() }
            phase = .editing
        case .failed(let message):
            if asGuest { guest?.resetChallenge() }
            error = message
            phase = .editing
        case .paidButIncomplete(let purchase, let message):
            paidPurchase = purchase
            error = message
            phase = .editing
        }
    }

}

/// A product purchase that went through, as its sheet shows it.
public struct CompletedProductPurchase: Sendable, Hashable {
    /// What the card was charged: the order's total less any gift card.
    public let amount: Int
    /// The order's total, which the bought view's "Paid" line shows when no
    /// card it knows paid (a gift card covered it, or a live card form
    /// reports none back) — the web's `purchasedPaymentLines`.
    public var total: Int
    public let cardBrand: String?
    public let cardLast4: String?
    public var confirmationCode: String?
    public let wasGift: Bool
}
