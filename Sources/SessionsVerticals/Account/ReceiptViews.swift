import SwiftUI
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Paying a balance

/// Purchases whose payment Stripe confirmed and the server has not recorded
/// yet. Kept on disk, so neither leaving the screen nor the app being killed
/// between Stripe's confirmation and `completePurchase` can put the buyer
/// through Stripe a second time.
final class ConfirmedBalancePayments: @unchecked Sendable {
    static let shared = ConfirmedBalancePayments(defaults: .standard)

    private let defaults: UserDefaults
    private let key = "sessions.balancePayment.confirmed"
    private let lock = NSLock()

    init(defaults: UserDefaults) { self.defaults = defaults }

    private var ids: Set<String> {
        get { Set(defaults.stringArray(forKey: key) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: key) }
    }

    func contains(_ purchase: ID) -> Bool { lock.withLock { ids.contains(purchase.rawValue) } }
    func insert(_ purchase: ID) { lock.withLock { _ = ids.insert(purchase.rawValue) } }
    func remove(_ purchase: ID) { lock.withLock { _ = ids.remove(purchase.rawValue) } }
    func removeAll() { lock.withLock { ids = [] } }
}

/// Settles what an order still owes, the web's pay page: an optional gift
/// card priced first by the read-only settlement preview, then
/// `collectPurchaseBalance` — which settles outright when the card covers it
/// all, or mints an intent for what is left — Stripe's sheet, and
/// `completePurchase` to record it.
///
/// What is owed is re-read before every collect: a balance settled elsewhere
/// is never charged again, and one that changed since the buyer read it is
/// shown to them before anything is taken.
///
/// Once Stripe has confirmed a payment the purchase is remembered (on disk)
/// until `completePurchase` gives a definite answer, and a retry runs only
/// `completePurchase` — never `collectPurchaseBalance` again, which would mint
/// a second intent and could charge twice. Only a thrown request, or a null
/// refusal with errors and no order, is the schema's "may have paid". An order
/// returned *with* errors is definite: the card was charged but the gift card
/// no longer covered its share, and that part is still owed.
@MainActor
@Observable
final class BalancePayment {
    /// What a `pay` came to.
    enum Outcome: Equatable {
        /// Nothing is owed any more (paid now, or already settled).
        case settled
        /// Stripe confirmed, but the order isn't recorded yet. Retry confirms.
        case confirming
        /// A definite answer short of settled — refused, the payment failed, or
        /// part is still owed. Reload to see where it stands.
        case refused
        /// What is owed changed since the buyer read it; nothing was taken.
        case changed
        /// Nothing happened: cancelled, or an error before any charge.
        case unchanged
    }

    typealias Collection = PurchaseBalanceCollectionQuery.Data.Collection
    typealias Preview = PurchaseBalanceSettlementPreviewQuery.Data.Preview

    /// The requests a payment makes, so a test can stand in for them.
    struct Steps {
        var collection: @MainActor (ID) async throws -> Collection?
        var preview: @MainActor (ID, String?) async throws -> Preview? = { _, _ in nil }
        var collect: @MainActor (ID, String?) async throws -> CollectPurchaseBalanceMutation.Data.Payload
        var present: @MainActor (PaymentRequest) async -> PaymentPresentation
        var complete: @MainActor (ID) async throws -> CompletePurchaseBalanceMutation.Data.Payload
    }

    private(set) var isPaying = false
    /// True while Stripe's own sheet stands over the pay sheet (never for a
    /// test-mode business): its progress steps aside.
    private(set) var isPresentingPayment = false
    var notice: Toast?
    /// The server's word on the gift-card code, for the pay sheet's field.
    private(set) var giftCardError: String?

    private let steps: Steps
    private let confirmed: ConfirmedBalancePayments

    init(steps: Steps, confirmed: ConfirmedBalancePayments = .shared) {
        self.steps = steps
        self.confirmed = confirmed
    }

    convenience init(host: AccountHost) {
        self.init(steps: Steps(
            collection: { try await host.client.run(PurchaseBalanceCollectionQuery(variables: .init(purchase: $0))).purchaseBalanceCollection },
            preview: { purchase, code in
                try await host.client.run(PurchaseBalanceSettlementPreviewQuery(
                    variables: .init(purchase: purchase, giftCardCode: code)
                )).purchaseBalanceSettlementPreview
            },
            collect: { purchase, code in
                try await host.client.run(CollectPurchaseBalanceMutation(
                    variables: .init(purchase: purchase, giftCardCode: code)
                )).collectPurchaseBalance
            },
            present: { await host.presentPayment($0) },
            complete: { try await host.client.run(CompletePurchaseBalanceMutation(variables: .init(purchase: $0))).completePurchase }
        ))
    }

    /// Whether `purchase` was paid through Stripe and only needs confirming.
    func isAwaitingConfirmation(_ purchase: ID) -> Bool { confirmed.contains(purchase) }

    /// The balance as it stands now, for the pay sheet; nil when unreadable.
    func collection(_ purchaseId: ID) async -> Collection? {
        try? await steps.collection(purchaseId)
    }

    /// Prices `giftCardCode` against the balance. Read-only.
    func preview(_ purchaseId: ID, giftCardCode: String?) async throws -> Preview? {
        try await steps.preview(purchaseId, giftCardCode)
    }

    /// What tapping Pay leads to.
    enum Start {
        /// The business sells gift cards: open the pay sheet to offer one.
        case sheet(BalancePayTarget)
        /// Went straight to Stripe (or settled, or failed) with this outcome.
        case finished(Outcome)
    }

    /// Pay was tapped: the pay sheet where a gift card could be redeemed,
    /// anywhere else straight to Stripe for the balance as just re-read.
    /// `shownAmount` is what the Pay button named: a balance that has moved
    /// since is shown to the buyer before anything opens.
    func start(purchaseId: ID, publishableKey: String?, shownAmount: Int? = nil) async -> Start {
        if confirmed.contains(purchaseId) {
            return .finished(await pay(purchaseId: purchaseId, publishableKey: publishableKey))
        }
        isPaying = true
        let collection = try? await steps.collection(purchaseId)
        isPaying = false
        if let collection, collection.status == "due", collection.amountCents > 0 {
            if let shownAmount, shownAmount != collection.amountCents {
                notice = .critical(Self.amountChanged(collection.amountCents, currency: collection.currency))
                return .finished(.changed)
            }
            // A test-mode business opens the sheet too, for the test card
            // that stands in for a card form there.
            let testMode = TestCard.isTestMode(publishableKey: collection.stripePublishableKey ?? publishableKey)
            if collection.businessSellsGiftCards || testMode {
                return .sheet(BalancePayTarget(purchaseId: purchaseId, publishableKey: publishableKey, collection: collection))
            }
        }
        return .finished(await pay(
            purchaseId: purchaseId,
            publishableKey: publishableKey,
            expectedAmount: collection?.amountCents
        ))
    }

    private static func amountChanged(_ cents: Int, currency: String) -> String {
        L10n.string("balance.amountChanged \(PurchaseReceiptSection.money(cents, currency: currency))", table: .commerce)
    }

    /// Pays what `purchaseId` owes, spending `giftCardCode` first when given.
    /// `expectedAmount` is the balance the buyer was shown: a different one on
    /// the re-read stops the payment and reports `.changed`. `expectedCharge`
    /// is what the button said the card would be charged (the balance less
    /// the gift card's share): an intent minted for anything else — the card's
    /// balance moved since it was priced — is never presented.
    func pay(
        purchaseId: ID,
        publishableKey: String?,
        giftCardCode: String? = nil,
        expectedAmount: Int? = nil,
        expectedCharge: Int? = nil,
        testCard: TestCard = .success
    ) async -> Outcome {
        isPaying = true
        giftCardError = nil
        defer { isPaying = false }
        if confirmed.contains(purchaseId) {
            return await complete(purchaseId, businessName: "")
        }
        do {
            // Re-read before every collect. A read that fails collects nothing:
            // charging a balance nobody could confirm is still owed is worse
            // than asking the buyer to try again.
            guard let collection = try await steps.collection(purchaseId) else {
                notice = .critical(L10n.string("balance.failed", table: .account))
                return .unchanged
            }
            if collection.status != "due" || collection.amountCents <= 0 {
                notice = .success(L10n.string("balance.settled", table: .account))
                return .settled
            }
            if let expectedAmount, expectedAmount != collection.amountCents {
                notice = .critical(Self.amountChanged(collection.amountCents, currency: collection.currency))
                return .changed
            }
            let key = collection.stripePublishableKey ?? publishableKey
            let businessName = collection.businessName

            let collected = try await steps.collect(purchaseId, giftCardCode?.nilIfBlank)
            if let first = collected.errors.first {
                if first.field?.contains("giftCardCode") == true {
                    giftCardError = first.message
                } else {
                    notice = .critical(collected.errors.combinedMessage ?? first.message)
                }
                return .unchanged
            }
            guard let session = collected.checkoutSession else {
                // No intent and no error: a gift card covered it all, or the
                // balance was settled in between.
                if (collected.purchase?.balanceDue ?? 0) <= 0 {
                    notice = .success(L10n.format("balance.paidBody", table: .account, businessName))
                    return .settled
                }
                notice = .critical(L10n.string("balance.failed", table: .account))
                return .unchanged
            }
            guard let key, !key.isEmpty else {
                notice = .critical(L10n.string("balance.failed", table: .account))
                return .unchanged
            }
            // The intent is for what the server staged now. If that is not what
            // the buyer agreed to pay, nothing is confirmed; the unconfirmed
            // intent simply expires.
            let agreed = expectedCharge ?? (giftCardCode?.nilIfBlank == nil ? collection.amountCents : nil)
            if let agreed, let minted = session.amount, minted != agreed {
                notice = .critical(Self.amountChanged(minted, currency: collection.currency))
                return .changed
            }

            let showsSheet = !TestCard.isTestMode(publishableKey: key)
            if showsSheet { isPresentingPayment = true }
            let presented = await steps.present(PaymentRequest(
                clientSecret: session.clientSecret,
                publishableKey: key,
                stripeAccountId: session.stripeAccountId,
                testCard: testCard
            ))
            isPresentingPayment = false
            switch presented {
            case .completed:
                confirmed.insert(purchaseId)
            case .canceled:
                return .unchanged
            case .failed(let message):
                notice = .critical(message)
                return .unchanged
            }
            return await complete(purchaseId, businessName: businessName)
        } catch {
            if error.isCancellation { return .unchanged }
            notice = .critical(L10n.string("balance.failed", table: .account))
            return .unchanged
        }
    }

    /// Records a payment Stripe already confirmed.
    private func complete(_ purchaseId: ID, businessName: String) async -> Outcome {
        let result: CompletePurchaseBalanceMutation.Data.Payload
        do {
            result = try await steps.complete(purchaseId)
        } catch {
            notice = .success(L10n.string("balance.confirming", table: .account))
            return .confirming
        }
        switch Self.classify(result) {
        case .settled:
            confirmed.remove(purchaseId)
            notice = .success(L10n.format("balance.paidBody", table: .account, businessName))
            return .settled
        case .definite:
            // Closed, open to pay afresh, or charged with part still owed —
            // either way the server has answered, and a retry must not
            // confirm again.
            confirmed.remove(purchaseId)
            notice = .critical(result.errors.combinedMessage ?? L10n.string("balance.failed", table: .account))
            return .refused
        case .unknown:
            notice = .success(L10n.string("balance.confirming", table: .account))
            return .confirming
        }
    }

    enum Completion: Equatable { case settled, definite, unknown }

    /// How to read a `completePurchase` answer. A refusal is definite; so is
    /// an order returned alongside errors (the charge was recorded, the gift
    /// card's share was not). Errors with neither are "may have paid".
    nonisolated static func classify(_ result: CompletePurchaseBalanceMutation.Data.Payload) -> Completion {
        if result.refusal == "fulfillmentRefused" || result.refusal == "paymentNotSucceeded" { return .definite }
        if result.errors.isEmpty { return result.refusal == nil ? .settled : .unknown }
        return result.refusal == nil && result.purchase != nil ? .definite : .unknown
    }
}

// MARK: - Receipt

@MainActor
@Observable
final class ReceiptModel {
    private(set) var status: LoadStatus<Receipt?> = .idle
    /// What is on screen is kept from last time, not yet refreshed.
    private(set) var needsRefresh = false

    struct Receipt: Sendable, Hashable {
        let order: ReceiptOrderData
        let publishableKey: String?
    }

    private let host: AccountHost
    private let entitlementId: ID

    init(host: AccountHost, entitlementId: ID) {
        self.host = host
        self.entitlementId = entitlementId
        // Opens on the receipt as it was last time; `load` refreshes it.
        if let cached = host.client.cached(EntitlementReceiptQuery()) {
            status = .loaded(Self.receipt(from: cached, entitlementId: entitlementId))
            needsRefresh = true
        }
    }

    func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await host.client.run(EntitlementReceiptQuery())
            let receipt = Self.receipt(from: result, entitlementId: entitlementId)
            needsRefresh = false
            if case .loaded(let current) = status, current == receipt { return }
            status = .loaded(receipt)
        } catch {
            if case .loaded = status {} else { status = error.isCancellation ? .idle : .failed(String(describing: error)) }
        }
    }

    private static func receipt(from data: EntitlementReceiptQuery.Data, entitlementId: ID) -> Receipt? {
        let entitlement = data.me?.entitlements.first { $0.id == entitlementId }
        return entitlement?.purchaseItem.map {
            Receipt(order: $0.purchase, publishableKey: entitlement?.product?.stripePublishableKey)
        }
    }
}

/// The receipt for the order behind one purchase: what was bought, the
/// discount, tax and tip, the total, how it was paid, and — when something is
/// still owed — the way to pay it.
public struct PurchaseReceiptSection: View {
    let entitlementId: ID
    let onPaid: () async -> Void

    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: ReceiptModel?
    @State private var payment: BalancePayment?
    @State private var paying: BalancePayTarget?
    @State private var copied: Toast?

    public init(entitlementId: ID, onPaid: @escaping () async -> Void = {}) {
        self.entitlementId = entitlementId
        self.onPaid = onPaid
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model?.status {
            case .loaded(let receipt?):
                content(receipt)
            case .loaded(nil), .failed:
                EmptyView()
            default:
                skeleton
            }
        }
        .toast(Binding(
            get: { payment?.notice ?? copied },
            set: { payment?.notice = $0; copied = $0 }
        ))
        // Made on appear, not only in the task, so a kept answer draws on
        // the first frame rather than after a skeleton.
        .onAppear { if model == nil { model = ReceiptModel(host: host, entitlementId: entitlementId) } }
        .task {
            if model == nil {
                let model = ReceiptModel(host: host, entitlementId: entitlementId)
                self.model = model
                payment = BalancePayment(host: host)
            }
            // A load cancelled because the screen was left goes back to `.idle`;
            // run it again on return rather than leaving the skeleton up.
            if let model, model.status.needsLoad || model.needsRefresh { await model.load() }
        }
    }

    /// The receipt's own shape while it loads: the heading and its date,
    /// then the card's item, subtotal, total and confirmation lines.
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                SkeletonText(characters: 8, font: SessionsTypography.sectionTitle)
                SkeletonText(characters: 22, font: SessionsTypography.caption)
            }
            VStack(spacing: 0) {
                skeletonLine(label: 20, value: 7, font: SessionsTypography.rowSubtitle)
                Divider().padding(.horizontal, SessionsSpacing.md)
                skeletonLine(label: 9, value: 7, font: SessionsTypography.rowSubtitle)
                skeletonLine(label: 6, value: 7, font: SessionsTypography.rowTitleStrong)
                Divider().padding(.horizontal, SessionsSpacing.md)
                skeletonLine(label: 12, value: 8, font: SessionsTypography.rowSubtitle)
            }
            .sessionsCardSurface(padding: 0)
        }
        .accessibilityHidden(true)
    }

    private func skeletonLine(label: Int, value: Int, font: Font) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            SkeletonText(characters: label, font: font)
            Spacer(minLength: SessionsSpacing.sm)
            SkeletonText(characters: value, font: font)
        }
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
    }

    private func content(_ receipt: ReceiptModel.Receipt) -> some View {
        let order = receipt.order
        let money = { (amount: Int) in Self.money(amount, currency: order.currency) }
        return VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
            SectionHeader(
                L10n.string("receipt.heading", table: .account),
                subtitle: L10n.format("receipt.purchasedOn", table: .account, order.placedAt.date.formatted(date: .abbreviated, time: .omitted))
            )
            VStack(spacing: 0) {
                ForEach(order.items, id: \.id) { item in
                    line(
                        (item.price?.quantityStep ?? 1) > 1
                            ? L10n.format("receipt.ticketSet", table: .account, "\(item.quantity)", item.name)
                            : item.quantity > 1 ? L10n.format("receipt.quantity", table: .account, item.name, "\(item.quantity)") : item.name,
                        money(item.totalAmount)
                    )
                }
                Divider().padding(.horizontal, SessionsSpacing.md)
                line(L10n.string("receipt.subtotal", table: .account), money(order.subtotal), subdued: true)
                if order.discountTotal > 0 {
                    line(L10n.string("receipt.discount", table: .account), "−\(money(order.discountTotal))", subdued: true)
                }
                if order.taxTotal > 0 {
                    line(L10n.string("receipt.tax", table: .account), money(order.taxTotal), subdued: true)
                }
                if order.tipTotal > 0 {
                    line(L10n.string("receipt.tip", table: .account), money(order.tipTotal), subdued: true)
                }
                if let donation = order.donationTotal, donation > 0 {
                    line(L10n.string("receipt.donation", table: .account), money(donation), subdued: true)
                }
                line(L10n.string("receipt.total", table: .account), order.total == 0 ? L10n.string("receipt.free", table: .account) : money(order.total), strong: true)
                let paid = order.fundings.filter { $0.source != "waived" && $0.source != "released" }
                if !paid.isEmpty {
                    Divider().padding(.horizontal, SessionsSpacing.md)
                    ForEach(paid, id: \.id) { funding in
                        line(Self.method(funding), money(funding.amount), subdued: true, systemImage: Self.icon(funding))
                    }
                }
                if order.balanceDue > 0 {
                    Divider().padding(.horizontal, SessionsSpacing.md)
                    line(L10n.string("receipt.balance", table: .account), money(order.balanceDue), strong: true, critical: true)
                }
                Divider().padding(.horizontal, SessionsSpacing.md)
                confirmation(order.confirmationCode)
            }
            .sessionsCardSurface(padding: 0)

            if order.balanceDue > 0, let payment {
                VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                    Button(payment.isAwaitingConfirmation(order.id)
                        ? L10n.string("balance.checkPayment", table: .account)
                        : L10n.format("balance.pay", table: .account, money(order.balanceDue))) {
                        Task {
                            switch await payment.start(purchaseId: order.id, publishableKey: receipt.publishableKey, shownAmount: order.balanceDue) {
                            case .sheet(let target):
                                paying = target
                            case .finished(let outcome):
                                await finished(outcome)
                            }
                        }
                    }
                    .buttonStyle(.sessions(.primary, isLoading: payment.isPaying))
                    .disabled(payment.isPaying)
                    Text(L10n.string("balance.taxNote", table: .account))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: order.balanceDue)
        .sheet(item: $paying) { target in
            if let payment {
                BalancePaySheet(target: target, payment: payment) { outcome in
                    Task { await finished(outcome) }
                }
                .brandedSheet(brand)
            }
        }
    }

    /// Reloads the receipt after anything that may have moved the balance.
    private func finished(_ outcome: BalancePayment.Outcome) async {
        guard outcome != .unchanged else { return }
        await model?.load()
        await onPaid()
    }

    private func line(
        _ label: String,
        _ value: String,
        subdued: Bool = false,
        strong: Bool = false,
        critical: Bool = false,
        systemImage: String? = nil
    ) -> some View {
        HStack(spacing: SessionsSpacing.sm) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(Color.sessionsSubduedText)
            }
            Text(label)
                .foregroundStyle(subdued ? Color.sessionsSubduedText : brand.surfacePrimaryText)
            Spacer(minLength: SessionsSpacing.sm)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(critical ? Color.sessionsCriticalText : (subdued ? Color.sessionsSubduedText : brand.surfacePrimaryText))
        }
        .font(strong ? SessionsTypography.rowTitleStrong : SessionsTypography.rowSubtitle)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
    }

    private func confirmation(_ code: String) -> some View {
        HStack {
            Text(L10n.string("receipt.confirmation", table: .account))
                .foregroundStyle(Color.sessionsSubduedText)
            Spacer()
            Text(code)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
            #if canImport(UIKit)
            Button {
                UIPasteboard.general.string = code
                copied = .success(L10n.string("common.copied", table: .account))
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .tint(brand.accentTextColor)
            .accessibilityLabel(L10n.string("common.copy", table: .account))
            #endif
        }
        .font(SessionsTypography.rowSubtitle)
        .padding(SessionsSpacing.md)
    }

    static func method(_ funding: ReceiptOrderData.Funding) -> String {
        switch funding.source {
        case "giftCard":
            let last4 = funding.giftCard?.giftCardCode.map { String($0.suffix(4)) }
            return [L10n.string("receipt.giftCard", table: .account), last4.map { "•••• \($0)" }].compactMap { $0 }.joined(separator: " ")
        case "external":
            return L10n.string("receipt.inPerson", table: .account)
        default:
            let brand = funding.payment?.card?.brand?.capitalized ?? L10n.string("receipt.card", table: .account)
            guard let last4 = funding.payment?.card?.last4 else { return brand }
            return "\(brand) •••• \(last4)"
        }
    }

    static func icon(_ funding: ReceiptOrderData.Funding) -> String {
        switch funding.source {
        case "giftCard": "giftcard"
        case "external": "banknote"
        default: "creditcard"
        }
    }

    nonisolated static func money(_ cents: Int, currency: String) -> String {
        Money.format(cents, currencyCode: currency.uppercased())
    }
}

// MARK: - Balances due

@MainActor
@Observable
final class OutstandingBalancesModel {
    struct Row: Identifiable, Sendable, Hashable {
        let id: ID
        let title: String
        let placedAt: Date
        let balanceDue: Int
        let currency: String

        var amount: String { PurchaseReceiptSection.money(balanceDue, currency: currency) }
    }

    private(set) var rows: [Row] = []
    /// The last load failed with nothing loaded before it: the section says
    /// so, with Try again, rather than looking like nothing is owed.
    private(set) var failed = false
    /// A refresh failed over rows already shown: they stay, and this toasts.
    var notice: Toast?
    let payment: BalancePayment
    private let host: AccountHost
    private var loaded = false

    init(host: AccountHost) {
        self.host = host
        self.payment = BalancePayment(host: host)
    }

    func load() async {
        let result: OutstandingOrdersQuery.Data
        do {
            result = try await host.client.run(OutstandingOrdersQuery(
                variables: .init(business: host.businessId.map { EntityRef(id: $0) })
            ))
        } catch {
            // Leaving the screen is not a failure.
            if error.isCancellation { return }
            if loaded {
                notice = .critical(L10n.string("balance.loadFailed", table: .account), detail: error.sessionsFriendlyMessage)
            } else {
                failed = true
            }
            return
        }
        loaded = true
        failed = false
        rows = (result.me?.orders.nodes ?? [])
            .filter { $0.balanceDue > 0 }
            .map { order in
                Row(
                    id: order.id,
                    title: order.items.first?.name
                        ?? L10n.format("balance.orderDescription", table: .account, order.placedAt.date.formatted(date: .abbreviated, time: .omitted)),
                    placedAt: order.placedAt.date,
                    balanceDue: order.balanceDue,
                    currency: order.currency
                )
            }
    }
}

/// Orders that still owe something, each with its own "Pay" — the order
/// history's "$X due" tags on web, made payable. Renders nothing when the
/// viewer owes nothing.
public struct OutstandingBalancesSection: View {
    @Environment(AccountHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @State private var model: OutstandingBalancesModel?
    @State private var paying: BalancePayTarget?
    private let refreshID: Int

    /// `refreshID`: bump it (from the screen's pull-to-refresh) to load the
    /// balances again with everything else.
    public init(refreshID: Int = 0) {
        self.refreshID = refreshID
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let model, model.failed, model.rows.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(L10n.string("balance.heading", table: .account))
                    HStack(spacing: SessionsSpacing.md) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(Color.sessionsSubduedText)
                        Text(L10n.string("balance.loadFailed", table: .account))
                            .font(SessionsTypography.rowSubtitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                        Spacer(minLength: SessionsSpacing.sm)
                        Button(L10n.string("balance.retry", table: .account)) {
                            Task { await model.load() }
                        }
                        .buttonStyle(.sessions(.secondary, fullWidth: false))
                    }
                    .padding(SessionsSpacing.md)
                    .sessionsCardSurface(padding: 0)
                }
                .modifier(SelfHidingSectionPadding())
                .transition(.opacity)
            } else if let model, !model.rows.isEmpty {
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SectionHeader(L10n.string("balance.heading", table: .account))
                    VStack(spacing: 0) {
                        ForEach(model.rows) { row in
                            HStack(spacing: SessionsSpacing.md) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundStyle(Color.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.title)
                                        .font(SessionsTypography.rowTitle)
                                        .foregroundStyle(brand.surfacePrimaryText)
                                    Text(L10n.format("balance.due", table: .account, row.amount))
                                        .font(SessionsTypography.caption)
                                        .foregroundStyle(Color.sessionsSubduedText)
                                }
                                Spacer(minLength: SessionsSpacing.sm)
                                Button(model.payment.isAwaitingConfirmation(row.id)
                                    ? L10n.string("balance.checkPayment", table: .account)
                                    : L10n.format("balance.pay", table: .account, row.amount)) {
                                    Task {
                                        switch await model.payment.start(purchaseId: row.id, publishableKey: nil, shownAmount: row.balanceDue) {
                                        case .sheet(let target):
                                            paying = target
                                        case .finished(let outcome):
                                            if outcome != .unchanged { await model.load() }
                                        }
                                    }
                                }
                                .buttonStyle(.sessions(.primary, isLoading: model.payment.isPaying, fullWidth: false))
                                .disabled(model.payment.isPaying)
                            }
                            .padding(SessionsSpacing.md)
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                            if row.id != model.rows.last?.id { Divider().padding(.leading, SessionsSpacing.md) }
                        }
                    }
                    .sessionsCardSurface(padding: 0)
                }
                .modifier(SelfHidingSectionPadding())
                .transition(.opacity)
            }
        }
        .animation(.snappy, value: model?.rows)
        .sheet(item: $paying) { target in
            if let model {
                BalancePaySheet(target: target, payment: model.payment) { outcome in
                    if outcome != .unchanged { Task { await model.load() } }
                }
                .brandedSheet(brand)
            }
        }
        .toast(Binding(get: { model?.payment.notice }, set: { model?.payment.notice = $0 }))
        .toast(Binding(get: { model?.notice }, set: { model?.notice = $0 }))
        .task(id: "\(host.businessId?.rawValue ?? "")-\(refreshID)") {
            let model = self.model ?? OutstandingBalancesModel(host: host)
            self.model = model
            await model.load()
        }
    }
}
