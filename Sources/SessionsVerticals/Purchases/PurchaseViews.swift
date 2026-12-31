import SwiftUI
import SessionsDesignSystem
import SessionsModels
#if canImport(UIKit)
import UIKit
#endif

/// The viewer's purchases: one list of what they hold and pay with
/// (passes, memberships, gift cards), searched and filtered on the phone —
/// by name, business or a gift card's last four; by type; and on Sessions
/// Go, which spans businesses, by business. What they still owe sits above
/// it. Every order they placed is one step away, on the ⋯ menu's Orders.
/// The web's `AccountPurchasesPage`.
public struct PurchasesScreen: View {
    @Environment(VerticalsHost.self) private var host
    @Environment(AccountHost.self) private var accountHost
    @Environment(\.brandTheme) private var brand
    @State private var model: OwnedProductsModel?
    @State private var filter = PurchaseFilter()
    @State private var showsOrders = false
    /// A purchase its row's press and hold opened (View details): the same
    /// page its tap pushes.
    @State private var peeked: OwnedProduct?
    /// Set for a white-label app, which only lists its own business.
    let businessHandle: String?
    /// The business the orders are scoped to: Go's account inside one
    /// business passes it; white label's comes from its account host.
    let businessId: ID?

    public init(businessHandle: String? = nil, businessId: ID? = nil) {
        self.businessHandle = businessHandle
        self.businessId = businessId
    }

    /// One business's purchases, so rows don't name it and there's no filter.
    private var isScoped: Bool { businessHandle != nil }
    private var scope: ID? { businessId ?? accountHost.businessId }

    private var loaded: [OwnedProduct] {
        if case .loaded(let products) = model?.status { return products }
        return []
    }

    public var body: some View {
        LoadingView(
            model?.status ?? .idle,
            // Never the bare empty state: what's owed still shows above an
            // empty list, and Orders stays a tap away.
            isEmpty: { _ in false },
            retry: { Task { await model?.load() } }
        ) { products in
            let shown = filter.apply(to: products)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    if !filter.isFiltering {
                        // What the viewer still owes, with the way to pay it.
                        OutstandingBalancesSection()
                    }
                    if !shown.isEmpty {
                        rows(shown)
                    } else if filter.isFiltering {
                        SessionsEmptyState(
                            L10n.string("purchases.noMatch", table: .account),
                            systemImage: "magnifyingglass",
                            compact: true
                        )
                        .frame(maxWidth: .infinity)
                    } else {
                        SessionsEmptyState(
                            L10n.string("purchases.empty.title"),
                            message: L10n.string("purchases.empty.description"),
                            systemImage: "bag"
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, SessionsSpacing.xl)
                    }
                }
                .padding()
                .sessionsAnimation(value: filter)
            }
        } empty: {
            EmptyView()
        } skeleton: {
            ScrollView {
                PurchaseRowsSkeleton(count: 4).padding()
            }
            .scrollDisabled(true)
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(L10n.string("purchases.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $filter.search,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: L10n.string("purchases.search", table: .account)
        )
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) { filterMenu }
            ToolbarItem(placement: .primaryAction) { moreMenu }
        }
        .navigationDestination(for: OwnedProduct.self) { purchase in
            PurchaseDetailView(purchase: purchase, showsBusiness: !isScoped) {
                await model?.load()
            }
        }
        .navigationDestination(item: $peeked) { purchase in
            PurchaseDetailView(purchase: purchase, showsBusiness: !isScoped) {
                await model?.load()
            }
        }
        .navigationDestination(isPresented: $showsOrders) {
            PurchaseOrdersScreen(scope: scope, showsBusiness: !isScoped)
        }
        .refreshable { await model?.load() }
        .task {
            if model == nil {
                // Opens on last time's list, then refreshes it.
                model = OwnedProductsModel(host: host, businessHandle: businessHandle)
                await model?.load()
            } else if model?.status.needsLoad == true {
                await model?.load()
            }
        }
    }

    /// Type, and across businesses, Business.
    private var filterMenu: some View {
        SessionsFilterMenu(isFiltering: filter.kind != nil || filter.business != nil) {
            Picker(OrderKindFilter.title, selection: $filter.kind) {
                Text(OrderCopy.any).tag(OwnedProduct.Kind?.none)
                ForEach(PurchaseFilter.kinds, id: \.self) { kind in
                    Text(PurchaseFilter.label(kind)).tag(OwnedProduct.Kind?.some(kind))
                }
            }
            .pickerStyle(.menu)
            let businesses = PurchaseFilter.businesses(in: loaded)
            if !isScoped, businesses.count > 1 {
                Picker(OrderCopy.business, selection: $filter.business) {
                    Text(OrderCopy.any).tag(String?.none)
                    ForEach(businesses, id: \.self) { name in
                        Text(name).tag(String?.some(name))
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }

    /// Elsewhere: every order the viewer placed.
    private var moreMenu: some View {
        Menu {
            Button {
                showsOrders = true
            } label: {
                Label(OrderCopy.title, systemImage: "list.bullet.rectangle")
            }
        } label: {
            Label(L10n.string("purchases.moreActions", table: .account), systemImage: "ellipsis")
        }
    }

    private func rows(_ products: [OwnedProduct]) -> some View {
        VStack(spacing: 0) {
            ForEach(products) { purchase in
                NavigationLink(value: purchase) {
                    PurchaseRow(row: purchase, showsBusiness: !isScoped)
                        .padding(SessionsSpacing.md)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .purchasePeek(purchase, showsBusiness: !isScoped) { peeked = purchase }
                if purchase.id != products.last?.id {
                    Divider().padding(.leading, SessionsSpacing.md + ProductMiniCard.Size.list.width + SessionsSpacing.md)
                }
            }
        }
        .sessionsCardSurface(padding: 0)
    }
}

/// What narrows the Purchases list, all on the phone: a search over each
/// purchase's name, its business and a gift card's last four; its type; and
/// across businesses, its business.
struct PurchaseFilter: Hashable, Sendable {
    var search = ""
    var kind: OwnedProduct.Kind?
    /// The business's name, as the rows show it.
    var business: String?

    /// The types the filter offers.
    static let kinds: [OwnedProduct.Kind] = [.pass, .membership, .giftCard]

    var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || kind != nil || business != nil
    }

    func apply(to products: [OwnedProduct]) -> [OwnedProduct] {
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return products.filter { product in
            if let kind, product.kind != kind { return false }
            if let business, product.businessName != business { return false }
            return words.isEmpty || Self.matches(product, search: words)
        }
    }

    /// Whether `search` is in its name, its business's name, or (a gift
    /// card) the last four of its code, as its row shows them.
    static func matches(_ product: OwnedProduct, search: String) -> Bool {
        var fields = [product.name, product.businessName ?? ""]
        if product.kind == .giftCard, let code = product.giftCardCode, !code.isEmpty {
            fields.append(String(code.suffix(4)))
        }
        return fields.contains { $0.localizedStandardContains(search) }
    }

    /// Each business the purchases are from, once, A to Z.
    static func businesses(in products: [OwnedProduct]) -> [String] {
        Array(Set(products.compactMap(\.businessName)))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func label(_ kind: OwnedProduct.Kind) -> String {
        switch kind {
        case .membership: L10n.string("purchases.filter.memberships", table: .account)
        case .giftCard: L10n.string("purchases.filter.giftCards", table: .account)
        default: L10n.string("purchases.filter.passes", table: .account)
        }
    }
}

/// ``PurchaseRow``s' shape while the list loads.
struct PurchaseRowsSkeleton: View {
    var count = 2

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                OrderRowSkeleton().padding(SessionsSpacing.md)
                if index < count - 1 { Divider() }
            }
        }
        .sessionsCardSurface(padding: 0)
        .accessibilityHidden(true)
    }
}

/// One purchase in a buyer's list: its small card (its art or its
/// business's accent, the business's mark, a meter of what's left), its
/// name, one line for the date that matters, and at the trailing edge what's
/// left — the count, or a gift card's balance.
///
/// A live purchase carries no tag: only one that has ended or needs
/// attention says so (Expired, Used up, Cancelled, Redeemed, Gift not
/// claimed, Payment due). The line under the name is when it renews or runs
/// out, its hold, or — with no end date — when it was bought; a billing
/// problem takes its place. A money line follows only while the order it
/// was bought on still owes something. The staff apps' customer lists keep
/// their full detail.
public struct PurchaseCard: View {
    let row: OwnedProduct
    let showsBusiness: Bool

    public init(row: OwnedProduct, showsBusiness: Bool = false) {
        self.row = row
        self.showsBusiness = showsBusiness
    }

    public var body: some View {
        SessionsCard {
            PurchaseRow(row: row, showsBusiness: showsBusiness)
        }
    }
}

/// ``PurchaseCard``'s content without its card: a Purchases row, in a list
/// that draws the grouping. A gift card names its code beside its name.
public struct PurchaseRow: View {
    let row: OwnedProduct
    let showsBusiness: Bool
    @Environment(VerticalsHost.self) private var host
    @Environment(\.productCardIssuer) private var appIssuer

    public init(row: OwnedProduct, showsBusiness: Bool = false) {
        self.row = row
        self.showsBusiness = showsBusiness
    }

    public var body: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.md) {
            ProductMiniCard(
                kind: row.kind.cardKind,
                issuer: row.cardIssuer(fallback: appIssuer),
                artURL: row.artURL,
                remaining: row.remainingShare,
                total: row.remainingShare == nil ? nil : row.totalSessions,
                size: .list
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                    // A gift card's code beside it, where a tag would sit: a
                    // fact about the card, not a state it's in. Its last
                    // four, as a payment mark names it; the whole code is on
                    // the card's own page. The name goes first: the code
                    // only gives way once the name is whole.
                    let code = row.kind == .giftCard ? GiftCardCodeLabel.last4(row.giftCardCode) : nil
                    Text(row.name)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(.primary)
                        .lineLimit(code == nil ? nil : 1)
                        .layoutPriority(1)
                    if code != nil {
                        GiftCardCodeLabel(code: row.giftCardCode)
                    }
                    if PurchaseStatus.isTagged(row.status) {
                        StatusBadge(PurchaseStatus.label(row.status), tone: PurchaseStatus.tone(row.status))
                    }
                }
                if let issue = row.billingIssue {
                    Label(issue, systemImage: "exclamationmark.triangle.fill")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsCriticalText)
                } else if let line = secondaryLine {
                    Text(line)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                // Only while something is still owed on it.
                if let due = row.balanceDue, due > 0 {
                    Text(L10n.format("orders.balanceDue %@", table: .account, host.money(due)))
                        .font(SessionsTypography.caption.weight(.semibold))
                        .foregroundStyle(Color.sessionsWarningText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let remaining = row.sessionsRemaining {
                // More left than one pass holds (credits stacked at the desk):
                // the count alone, not "4 /1".
                PurchaseRemainingCount(remaining: remaining, total: row.totalSessions.flatMap { $0 >= remaining ? $0 : nil })
            } else if row.kind == .giftCard, let balance = row.balanceRemaining {
                PurchaseRemainingAmount(amount: host.money(balance))
            }
        }
    }

    /// "Expires Dec 3 · Harbour Yoga": the date that matters, then the business
    /// in a list across businesses — last, so a long name is what wraps.
    private var secondaryLine: String? {
        let business = showsBusiness ? row.businessName : nil
        let date = PurchaseDates.renewal(row) ?? row.purchasedAt.map {
            L10n.format("purchases.purchasedOn %@", table: .products, PurchaseDates.day($0))
        }
        let parts = [date, business].compactMap { $0 }
        return parts.isEmpty ? nil : FactLine.join(parts, keepingPartsWhole: false)
    }
}

/// A gift card's balance over "REMAINING", where a pass's count sits.
struct PurchaseRemainingAmount: View {
    let amount: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(amount)
                .font(SessionsTypography.numberMedium)
                .monospacedDigit()
            Text(L10n.string("card.remaining", table: .products))
                .font(SessionsTypography.captionSmall.weight(.bold))
                .kerning(0.6)
                .textCase(.uppercase)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(format: L10n.string("purchases.balance %@"), amount))
    }
}

/// "2 /5" over "REMAINING", at a purchase row's trailing edge.
struct PurchaseRemainingCount: View {
    let remaining: Int
    let total: Int?

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text("\(Text("\(remaining)").font(SessionsTypography.numberMedium))\(Text(total.map { " /\($0)" } ?? "").font(SessionsTypography.rowSubtitle).foregroundStyle(Color.sessionsSubduedText))")
                .monospacedDigit()
            Text(L10n.string("card.remaining", table: .products))
                .font(SessionsTypography.captionSmall.weight(.bold))
                .kerning(0.6)
                .textCase(.uppercase)
                .foregroundStyle(Color.sessionsSubduedText)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total.map { L10n.string("purchases.sessionsOf \(remaining) \($0)") }
            ?? String(localized: "purchases.sessionsLeft \(remaining)", bundle: .module))
    }
}

extension OwnedProduct {
    /// The business whose card it is; `fallback` (the app's own business)
    /// when the row doesn't say.
    func cardIssuer(fallback: ProductCardIssuer? = nil) -> ProductCardIssuer? {
        guard let name = businessName else { return fallback }
        return ProductCardIssuer(name: name, iconURL: businessIconURL ?? fallback?.iconURL, accentHex: businessAccentHex)
    }

    /// The share left (0–1) for its meter; nil (full) when it isn't counted.
    var remainingShare: Double? {
        consumedFraction.map { 1 - $0 }
    }

    /// Its card, full size: a pass's stub punched for what's been used, with
    /// its last day; a membership's remaining count, meter and billing; a
    /// gift card's balance. A usable pass's stub head holds Book when the app
    /// has a schedule to go to.
    @MainActor @ViewBuilder
    func walletCard(issuer: ProductCardIssuer?, money: (Int) -> String, bookLabel: String, onBook: (() -> Void)?) -> some View {
        let expires = (expiresAt ?? (isMembership ? nil : currentPeriodEnd)).map {
            $0.date.formatted(SessionsDateFormat.style().month(.abbreviated).day().year())
        }
        let total = totalSessions
        let punches = kind == .pass ? total.flatMap { $0 > 1 && $0 <= 20 ? $0 : nil } : nil
        let used = punches.map { max(0, $0 - max(0, sessionsRemaining ?? $0)) } ?? 0
        let ticket = kind == .pass && (punches != nil || expires != nil)
            ? ProductCardTicket(
                punches: punches,
                used: used,
                expiresLabel: expires == nil ? nil : L10n.string("card.expires", table: .products),
                expiresValue: expires
            )
            : nil
        let remaining: (count: Int, total: Int, label: String)? = isMembership
            ? zip2(sessionsRemaining, total).map { ($0, $1, L10n.string("card.remaining", table: .products)) }
            : nil
        let footNote = isMembership ? billingInterval.map { ShopWording.billedNote(.init(interval: $0, count: 1)) } : nil
        let footValue = kind == .giftCard ? balanceRemaining.map(money) : nil
        let meter = isMembership && total != nil ? remainingShare : nil
        if kind == .pass, ticket != nil, let onBook, isUsable() {
            ProductCardFace(
                name: name, kind: kind.cardKind, kindLabel: kind.cardLabel, issuer: issuer, artURL: artURL,
                ticket: ticket, meta: [businessName].compactMap { $0 }
            ) {
                Button(action: onBook) {
                    HStack(spacing: 2) {
                        Text(bookLabel)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.bold))
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            ProductCardFace(
                name: name, kind: kind.cardKind, kindLabel: kind.cardLabel, issuer: issuer, artURL: artURL,
                ticket: ticket, meta: [businessName].compactMap { $0 },
                footNote: footNote, footValue: footValue, remaining: remaining, meterShare: meter
            )
        }
    }
}

private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}

public extension EnvironmentValues {
    /// The business whose cards a single-business app draws (a white
    /// label's own), for rows that don't carry their business.
    @Entry var productCardIssuer: ProductCardIssuer? = nil

    /// Takes a buyer to the business's schedule from one of its passes —
    /// the wallet card's Book. Nil where the app has no one schedule to go
    /// to (Go's purchases span businesses).
    @Entry var openBusinessSchedule: (@MainActor () -> Void)? = nil
}

enum PurchaseDates {
    static func day(_ date: DateTime) -> String {
        SessionsDateFormat.date(date.date)
    }

    /// "Renews Oct 31" for a membership, "Expires Oct 31" for anything else;
    /// "On hold until Oct 31" in their place while a hold is running or to come.
    static func renewal(_ row: OwnedProduct, now: Date = .now) -> String? {
        if let hold = row.hold { return holdLine(hold, now: now) }
        guard let when = row.expiresAt ?? row.currentPeriodEnd else { return nil }
        return row.isMembership && row.cancellationAt == nil
            ? String(format: L10n.string("purchases.renews %@"), day(when))
            : String(format: L10n.string("purchases.expires %@"), day(when))
    }

    /// "On hold until Oct 31", "On hold from Oct 3 to Oct 31", or "On hold"
    /// for one with no end date — the web's `onHoldUntil` / `holdScheduled`.
    /// `formatDay` tells a day; the booking sheet passes one in the
    /// business's time zone.
    static func holdLine(
        _ hold: EntitlementHoldPeriod,
        now: Date = .now,
        formatDay: (Date) -> String = { PurchaseDates.day(DateTime($0)) }
    ) -> String {
        switch hold.state(now: now) {
        case .running(let lastDay):
            return String(format: L10n.string("purchases.onHoldUntil %@"), formatDay(lastDay))
        case .scheduled(let from, let lastDay):
            return String(format: L10n.string("purchases.holdScheduled %@ %@"), formatDay(from), formatDay(lastDay))
        case .openEnded:
            return L10n.string("purchases.onHold")
        }
    }
}

/// A gift card's QR sheet, by the link it shows.
private struct GiftCardQRRoute: Identifiable {
    let code: String
    let url: URL
    var id: URL { url }
}

/// A purchase's detail: what's left on it, its gift-card code (and, while
/// it's live and unadded, its QR code), who it was bought for, and for a
/// membership, its card, cancel and resume.
public struct PurchaseDetailView: View {
    let initial: OwnedProduct
    let showsBusiness: Bool
    let onChange: () async -> Void

    @Environment(VerticalsHost.self) private var host
    @Environment(\.brandTheme) private var brand
    @Environment(\.toastCenter) private var toasts
    @Environment(\.openBusinessSchedule) private var openSchedule
    @Environment(\.productCardIssuer) private var appIssuer
    @State private var manage: MembershipManageModel?
    @State private var confirmation: ConfirmationRequest?
    /// The purchase as the last reload had it — a gift kept is now active.
    @State private var current: OwnedProduct?
    @State private var gift: PurchaseGiftModel?
    /// The pages of bookings it has paid for read so far (``PurchaseBookingsSection``).
    @State private var bookings = PurchaseBookingsPage()
    /// A gift card's "Show QR code" sheet.
    @State private var showingQR: GiftCardQRRoute?

    public init(purchase: OwnedProduct, showsBusiness: Bool = false, onChange: @escaping () async -> Void = {}) {
        self.initial = purchase
        self.showsBusiness = showsBusiness
        self.onChange = onChange
    }

    private var purchase: OwnedProduct { current ?? initial }

    private var cancellation: DateTime? { manage?.pendingCancellation ?? purchase.cancellationAt }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
                ProductCardStage {
                    purchase.walletCard(
                        issuer: purchase.cardIssuer(fallback: appIssuer),
                        money: host.money,
                        bookLabel: L10n.string("card.book", table: .products),
                        onBook: openSchedule
                    )
                }
                summary
                if let gift {
                    PurchaseGiftCard(model: gift, productName: purchase.name, onChange: reload)
                }
                if let issue = purchase.billingIssue {
                    banner(issue, systemImage: "exclamationmark.triangle.fill", tint: .sessionsCriticalText)
                }
                if let cancellation {
                    banner(
                        String(format: L10n.string("purchases.cancelsOn %@"), PurchaseDates.day(cancellation)),
                        systemImage: "clock.badge.xmark",
                        tint: .sessionsWarningText
                    )
                    .transition(.sessionsCollapse)
                }
                if purchase.isManageableMembership, let manage {
                    membershipActions(manage)
                }
                if let code = purchase.giftCardCode {
                    giftCard(code)
                }
                // Every booking it has paid for, each opening its session —
                // as the web's purchase page lists them.
                if purchase.kind != .giftCard {
                    PurchaseBookingsSection(page: bookings) {
                        bookings = await PurchaseBookingsSection.loadMore(purchase.id, after: bookings, host: host)
                    }
                }
                // The order behind it — lines, discount, tax, tip, total, how
                // it was paid — and the way to pay what it still owes.
                PurchaseReceiptSection(entitlementId: purchase.id, onPaid: onChange)
            }
            .padding()
            .sessionsAnimation(value: cancellation)
            .sessionsAnimation(value: manage?.error)
            .sessionsAnimation(value: purchase)
        }
        .background(brand.surfaceSecondaryBackground)
        .navigationTitle(purchase.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onAppear {
            if manage == nil { manage = MembershipManageModel(host: host, purchase: purchase) }
            if gift == nil, let held = purchase.gift { gift = PurchaseGiftModel(host: host, gift: held) }
        }
        .sessionsConfirmation($confirmation)
        .task(id: purchase.id) {
            guard purchase.kind != .giftCard else { return }
            bookings = await PurchaseBookingsSection.load(purchase.id, host: host)
        }
    }

    /// Reloads this purchase after a gift action, then the list behind it.
    private func reload() async {
        if let fresh = try? await OwnedProduct.reload(purchase.id, host: host) {
            current = fresh
            if let held = fresh.gift { gift?.update(held) }
            // A kept membership is now the viewer's own to manage.
            manage = MembershipManageModel(host: host, purchase: fresh)
        }
        await onChange()
    }

    private var cancelMessage: String {
        if let end = purchase.currentPeriodEnd {
            return String(format: L10n.string("purchases.cancel.message %@ %@"), purchase.name, PurchaseDates.day(end))
        }
        return String(format: L10n.string("purchases.cancel.messageNoDate %@"), purchase.name)
    }

    private var summary: some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(purchase.name).font(SessionsTypography.sectionTitle)
                        if showsBusiness, let business = purchase.businessName {
                            Text(business)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(Color.sessionsSubduedText)
                        }
                    }
                    Spacer()
                    // A live purchase carries no tag.
                    if PurchaseStatus.isTagged(purchase.status) {
                        StatusBadge(PurchaseStatus.label(purchase.status), tone: PurchaseStatus.tone(purchase.status))
                    }
                }
                if let remaining = purchase.sessionsRemaining, let total = purchase.totalSessions, remaining <= total {
                    // The card above punches (or meters) what's left; this
                    // says it in words.
                    Text(L10n.string("purchases.sessionsOf \(remaining) \(total)"))
                        .font(SessionsTypography.rowTitle)
                } else if let remaining = purchase.sessionsRemaining {
                    // A balance whose product no longer says how many it
                    // started with, or one bigger than the pass holds
                    // (stacked credits): the count left, as the row says it.
                    Text(String(localized: "purchases.sessionsLeft \(remaining)", bundle: .module))
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                } else if let unlimited = purchase.unlimitedLine {
                    Text(unlimited)
                        .font(SessionsTypography.rowTitle)
                } else if let balance = purchase.balanceRemaining {
                    Text(String(format: L10n.string("purchases.balance %@"), host.money(balance)))
                        .font(SessionsTypography.rowTitle)
                }
                if let line = PurchaseDates.renewal(purchase),
                   purchase.hold != nil || cancellation == nil || !purchase.isMembership {
                    Label(line, systemImage: purchase.hold == nil ? "calendar" : "pause.circle")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if purchase.isMembership, let card = manage?.card ?? purchase.card {
                    PaymentCardLabel(brand: card.brand, last4: card.last4)
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
                if let bought = purchase.purchasedAt {
                    Label(String(format: L10n.string("purchases.bought %@"), PurchaseDates.day(bought)), systemImage: "bag")
                        .font(SessionsTypography.caption)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
        }
    }

    private func giftCard(_ code: String) -> some View {
        SessionsCard {
            VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                Text(L10n.string("checkout.giftCardCode"))
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                HStack {
                    Text(code)
                        .font(.system(.body, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                    Spacer()
                    #if canImport(UIKit)
                    Button {
                        UIPasteboard.general.string = code
                        Haptics.notify(.success)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel(L10n.string("purchases.copyCode"))
                    .tint(brand.accentTextColor)
                    #endif
                }
                // A live card nobody has added yet hands on as a QR code
                // another phone scans.
                if let url = purchase.giftCardRedeemURL(origin: host.webOrigin) {
                    Button {
                        showingQR = GiftCardQRRoute(code: code, url: url)
                    } label: {
                        Label(L10n.string("codes.qr.show", table: .codes), systemImage: "qrcode")
                    }
                    .buttonStyle(.sessions(.secondary))
                    .padding(.top, SessionsSpacing.xs)
                    .transition(.sessionsCollapse)
                }
            }
        }
        .sheet(item: $showingQR) { route in
            GiftCardQRSheet(code: route.code, url: route.url, issuer: purchase.cardIssuer(fallback: appIssuer))
        }
    }

    private func membershipActions(_ manage: MembershipManageModel) -> some View {
        VStack(spacing: SessionsSpacing.sm) {
            // Worth offering right up to the last renewal, so it stays on a
            // membership that is already winding down.
            Button(L10n.string("purchases.updateCard")) {
                Task {
                    if await manage.updateCard() {
                        toasts.show(L10n.string("purchases.cardUpdated"))
                        await onChange()
                    }
                }
            }
            .buttonStyle(.sessions(.secondary, isLoading: manage.working == .updateCard))
            .disabled(manage.working != nil)

            if cancellation == nil {
                // Cancelling stops renewal at the period end and can be
                // resumed until then — a reversible switch, so it confirms in
                // the neutral tone rather than red.
                Button(L10n.string("purchases.cancel.title")) {
                    confirmation = cancelRequest(manage)
                }
                .buttonStyle(.sessions(.secondary))
                .disabled(manage.working != nil)
                .transition(.opacity)
            } else {
                Button(L10n.string("purchases.resume")) {
                    Task {
                        if await manage.resume() {
                            toasts.show(String(format: L10n.string("purchases.resumed %@"), purchase.name))
                            await onChange()
                        }
                    }
                }
                .buttonStyle(.sessions(.primary, isLoading: manage.working == .resume))
                .disabled(manage.working != nil)
                .transition(.opacity)
            }

            if let error = manage.error {
                SessionsInlineError(error)
            }
        }
    }

    private func cancelRequest(_ manage: MembershipManageModel) -> ConfirmationRequest {
        ConfirmationRequest(
            title: String(format: L10n.string("purchases.cancel.confirmTitle %@"), purchase.name),
            message: cancelMessage,
            confirmLabel: L10n.string("purchases.cancel.confirm"),
            illustration: .cancel,
            tone: .neutral,
            successMessage: String(format: L10n.string("purchases.cancelled %@"), purchase.name),
            failureMessage: String(format: L10n.string("purchases.cancelFailed %@"), purchase.name)
        ) {
            try await manage.cancel()
            await onChange()
        }
    }

    private func banner(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(SessionsSpacing.md)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
    }
}

/// A pass or membership's small card issued by the business on screen
/// (`\.productCardIssuer`): its icon, else its initials — for a place that
/// knows the kind but not the business, so no card ever goes without the
/// business's mark.
struct AppIssuerMiniCard: View {
    let kind: ProductCardKind
    var size: ProductMiniCard.Size = .mark
    /// The product's own artwork, drawn as the wallet draws its card.
    var artURL: URL? = nil
    @Environment(\.productCardIssuer) private var issuer

    var body: some View {
        ProductMiniCard(kind: kind, issuer: issuer, artURL: artURL, size: size)
    }
}
