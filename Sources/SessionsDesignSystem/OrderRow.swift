import SwiftUI

// MARK: - What an order row reads

/// One order, as an Orders list draws it — the buyer's Orders (Go and
/// white label) and a customer's Orders in the Business app. Each app
/// maps its own query's answer into this, with its money already formatted,
/// and ``OrderRow`` draws it: the web's `OrderListItem`.
public struct OrderSummary: Identifiable, Sendable, Hashable {
    /// The business an order or a product is from.
    public struct Business: Sendable, Hashable {
        public let name: String
        public let iconURL: URL?
        public let iconThumbHash: String?
        /// `#RRGGBB`, its cards' face.
        public let accentHex: String?

        public init(name: String, iconURL: URL? = nil, iconThumbHash: String? = nil, accentHex: String? = nil) {
            self.name = name
            self.iconURL = iconURL
            self.iconThumbHash = iconThumbHash
            self.accentHex = accentHex
        }

        var issuer: ProductCardIssuer {
            ProductCardIssuer(name: name, iconURL: iconURL, accentHex: accentHex)
        }

        var face: BookingFace {
            BookingFace(id: "business", name: name, url: iconURL, thumbHash: iconThumbHash)
        }
    }

    /// A catalogue product a line bought, or the pass or membership that
    /// paid for one.
    public struct Product: Sendable, Hashable {
        /// Its GraphQL type: `Pass`, `Membership`, `GiftCard`, `PhysicalProduct`.
        public let typename: String
        public let id: String?
        public let name: String?
        /// Its `featuredImage`.
        public let imageURL: URL?
        public let imageThumbHash: String?
        public let business: Business?

        public init(
            typename: String,
            id: String? = nil,
            name: String?,
            imageURL: URL? = nil,
            imageThumbHash: String? = nil,
            business: Business? = nil
        ) {
            self.typename = typename
            self.id = id
            self.name = name
            self.imageURL = imageURL
            self.imageThumbHash = imageThumbHash
            self.business = business
        }

        /// The small card it draws as; nil for a physical product, which
        /// shows its photo instead.
        public var cardKind: ProductCardKind? {
            switch typename {
            case "Pass": .pass
            case "Membership": .membership
            case "GiftCard": .giftCard
            default: nil
            }
        }
    }

    /// The session a line booked.
    public struct Session: Sendable, Hashable {
        /// The class or show: its activity's name, else the session's.
        public let title: String
        public let startAt: Date?
        public let staff: [BookingFace]

        public init(title: String, startAt: Date?, staff: [BookingFace] = []) {
            self.title = title
            self.startAt = startAt
            self.staff = staff
        }
    }

    public struct Line: Sendable, Hashable {
        /// `PurchaseItemKind`: `session`, `product`, `service`, `entry`, …
        public let kind: String
        public let name: String
        public let quantity: Int
        /// A physical product's pickup: false while it waits to be picked
        /// up; nil when nothing is handed over.
        public let fulfilled: Bool?
        public let product: Product?
        public let session: Session?
        /// The pass or membership that settled it.
        public let fundedBy: Product?

        public init(
            kind: String,
            name: String,
            quantity: Int = 1,
            fulfilled: Bool? = nil,
            product: Product? = nil,
            session: Session? = nil,
            fundedBy: Product? = nil
        ) {
            self.kind = kind
            self.name = name
            self.quantity = quantity
            self.fulfilled = fulfilled
            self.product = product
            self.session = session
            self.fundedBy = fundedBy
        }
    }

    /// One way money came in: a card payment, a gift card, the desk.
    public struct Funding: Sendable, Hashable {
        /// `PurchaseFundingSource`: `payment`, `giftCard`, `external`, …
        public let source: String
        public let amount: Int
        public let cardBrand: String?
        public let cardLast4: String?
        public let giftCardCode: String?

        public init(source: String, amount: Int, cardBrand: String? = nil, cardLast4: String? = nil, giftCardCode: String? = nil) {
            self.source = source
            self.amount = amount
            self.cardBrand = cardBrand
            self.cardLast4 = cardLast4
            self.giftCardCode = giftCardCode
        }
    }

    public let id: String
    /// `PurchaseStatus`: `pending`, `completed`, `cancelled`, …
    public let status: String
    /// "$45.00".
    public let total: String
    /// "$45.00" while something is owed; nil when paid in full.
    public let balanceDue: String?
    public let placedAt: Date
    /// The receipt's link, host-relative as the server sends it; nil on a
    /// pending checkout, which has nothing to receipt yet.
    public let receiptLink: String?
    /// Whose order it is.
    public let business: Business?
    public let lines: [Line]
    public let fundings: [Funding]

    public init(
        id: String,
        status: String,
        total: String,
        balanceDue: String?,
        placedAt: Date,
        receiptLink: String?,
        business: Business?,
        lines: [Line],
        fundings: [Funding]
    ) {
        self.id = id
        self.status = status
        self.total = total
        self.balanceDue = balanceDue
        self.placedAt = placedAt
        self.receiptLink = receiptLink
        self.business = business
        self.lines = lines
        self.fundings = fundings
    }
}

/// How an order was paid, drawn as a small monochrome mark and a few words.
public enum OrderPayment: Sendable, Hashable {
    /// A card: its network's mark and "•••• 4242".
    case card(brand: String?, last4: String?)
    /// A gift card: the gift card glyph and "•••• 1234".
    case giftCard(last4: String?)
    /// A pass or membership that settled lines: its kind's glyph and its name.
    case product(OrderSummary.Product)
    /// Paid at the desk.
    case inPerson
}

/// A problem an order still has. A completed, paid order has none: a row
/// is never tagged just for being fine.
public struct OrderTag: Sendable, Hashable {
    public let label: String
    public let tone: StatusBadge.Tone
}

public extension OrderSummary {
    /// The first line that booked a session.
    var bookedSession: Session? {
        lines.lazy.compactMap(\.session).first
    }

    /// Drawn as a session row: it booked a session and bought nothing to
    /// keep. An order that also bought a pass reads as that purchase.
    var isSessionOrder: Bool {
        bookedSession != nil && !lines.contains { $0.kind == "product" }
    }

    /// The product whose card leads the row: the first product line's.
    var leadProduct: Product? {
        lines.lazy.filter { $0.kind == "product" }.compactMap(\.product).first
            ?? lines.lazy.compactMap(\.product).first
    }

    /// "10 Class Package", "2× Hoodie, Coat check"; for a session order,
    /// the class or show it booked.
    var title: String {
        if isSessionOrder {
            var titles: [String] = []
            for session in lines.compactMap(\.session) where !titles.contains(session.title) {
                titles.append(session.title)
            }
            return titles.formatted(.list(type: .and, width: .narrow))
        }
        let products = lines.filter { $0.kind == "product" }
        let named = (products.isEmpty ? lines : products).filter { !$0.name.isEmpty }
        guard !named.isEmpty else { return L10n.string("orders.untitled", table: .orders) }
        return named.map { line in
            line.quantity > 1
                ? L10n.format("orders.itemQuantity %lld %@", table: .orders, line.quantity, line.name)
                : line.name
        }
        .formatted(.list(type: .and, width: .narrow))
    }

    /// Every way it was paid, each once, in the order the money came in:
    /// cards, gift cards, then what a pass or membership settled, then the
    /// desk. A write-off or a cancellation's release is not money and is
    /// never shown.
    var payments: [OrderPayment] {
        var seen = Set<String>()
        var cards: [OrderPayment] = []
        var giftCards: [OrderPayment] = []
        var products: [OrderPayment] = []
        var inPerson = false
        for funding in fundings where funding.amount > 0 {
            switch funding.source {
            case "payment":
                let key = "card:\(funding.cardBrand ?? ""):\(funding.cardLast4 ?? "")"
                if seen.insert(key).inserted {
                    cards.append(.card(brand: funding.cardBrand, last4: funding.cardLast4))
                }
            case "giftCard":
                let last4 = funding.giftCardCode.flatMap { $0.isEmpty ? nil : String($0.suffix(4)) }
                if seen.insert("giftCard:\(last4 ?? "")").inserted {
                    giftCards.append(.giftCard(last4: last4))
                }
            case "external":
                inPerson = true
            default:
                break
            }
        }
        for product in lines.compactMap(\.fundedBy) {
            let name = product.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty, seen.insert("product:\(product.id ?? name)").inserted else { continue }
            products.append(.product(product))
        }
        return cards + giftCards + products + (inPerson ? [.inPerson] : [])
    }

    /// Only what needs attention: money still owed, a checkout not finished,
    /// a cancelled order, something waiting to be picked up.
    var tags: [OrderTag] {
        var tags: [OrderTag] = []
        if let balanceDue {
            tags.append(OrderTag(label: L10n.format("orders.tag.due %@", table: .orders, balanceDue), tone: .warning))
        }
        switch status {
        case "pending":
            tags.append(OrderTag(label: L10n.string("orders.tag.pending", table: .orders), tone: .neutral))
        case "cancelled":
            tags.append(OrderTag(label: L10n.string("orders.tag.cancelled", table: .orders), tone: .neutral))
        default:
            break
        }
        if status != "cancelled", lines.contains(where: { $0.fulfilled == false }) {
            tags.append(OrderTag(label: L10n.string("orders.tag.awaitingPickup", table: .orders), tone: .neutral))
        }
        return tags
    }

    /// "Dec 3, 2026 · Harbour Yoga Downtown": when it was placed, and whose it is
    /// where the list spans businesses.
    func placedLine(showsBusiness: Bool, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = timeZone
        return [placedAt.formatted(style), showsBusiness ? business?.name : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// "Wed, Dec 3 · 6:00 PM · Harbour Yoga Downtown": when the session it booked
    /// starts, then whose it is where the list spans businesses — last, so a
    /// long business name is what truncates, never the date. Nil for a
    /// product order.
    func sessionLine(showsBusiness: Bool, business fallback: Business? = nil, timeZone: TimeZone = .current) -> String? {
        guard isSessionOrder, let session = bookedSession else { return nil }
        var day = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        day.timeZone = timeZone
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.timeZone = timeZone
        let parts: [String?] = [
            session.startAt?.formatted(day),
            session.startAt?.formatted(time),
            showsBusiness ? (business ?? fallback)?.name : nil,
        ]
        let line = parts.compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}

extension OrderPayment {
    /// What a screen reader says for it: "Visa ending in 4242".
    var spoken: String {
        switch self {
        case .card(let brand, let last4):
            return PaymentCardLabel.spoken(brand: brand, last4: last4)
        case .giftCard(let last4):
            let name = L10n.string("orders.payment.giftCard", table: .orders)
            return last4.map { L10n.format("orders.payment.endingIn %@ %@", table: .orders, name, $0) } ?? name
        case .product(let product):
            return product.name ?? ""
        case .inPerson:
            return L10n.string("orders.payment.inPerson", table: .orders)
        }
    }
}

// MARK: - Views

/// One order in a list. A session order leads with who runs it (the staff
/// member's photo, the business's mark on its corner; the mark alone when
/// nobody is named), then the class, when it starts (after the business,
/// across businesses) and how it was paid. A product order leads with the
/// product's small card, then what it bought, when it was placed and how it
/// was paid. Only a problem is tagged; the total trails. Draws no chrome of
/// its own: put it in a list or a grouped card.
public struct OrderRow: View {
    let order: OrderSummary
    let showsBusiness: Bool
    /// The business a single-business app's rows are from, for a product or
    /// an order that doesn't say.
    let business: OrderSummary.Business?
    let timeZone: TimeZone
    /// The surface the row sits on, which the session lead's rings cut
    /// into; the brand's card surface when nil.
    let ground: Color?

    @Environment(\.brandTheme) private var brand

    public init(
        order: OrderSummary,
        showsBusiness: Bool = false,
        business: OrderSummary.Business? = nil,
        timeZone: TimeZone = .current,
        ground: Color? = nil
    ) {
        self.order = order
        self.showsBusiness = showsBusiness
        self.business = business
        self.timeZone = timeZone
        self.ground = ground
    }

    private var orderBusiness: OrderSummary.Business? { order.business ?? business }

    /// The line under the title: when the session starts, or when the order
    /// was placed.
    private var whenLine: String {
        order.sessionLine(showsBusiness: showsBusiness, business: business, timeZone: timeZone)
            ?? order.placedLine(showsBusiness: showsBusiness, timeZone: timeZone)
    }

    public var body: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.md) {
            lead
            VStack(alignment: .leading, spacing: 2) {
                Text(order.title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(whenLine)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
                    .lineLimit(1)
                let payments = order.payments
                if !payments.isEmpty {
                    OrderPaymentMarks(payments: payments, issuer: business?.issuer)
                }
                let tags = order.tags
                if !tags.isEmpty {
                    HStack(spacing: SessionsSpacing.xs) {
                        ForEach(tags, id: \.self) { StatusBadge($0.label, tone: $0.tone) }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(order.total)
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(.primary)
                .monospacedDigit()
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    @ViewBuilder
    private var lead: some View {
        if order.isSessionOrder {
            // One face: who runs it. The rest of the staff stay on the
            // booking itself.
            BookingPeopleLead(
                staff: Array((order.bookedSession?.staff ?? []).prefix(1)),
                businessMark: orderBusiness?.face,
                ground: ground ?? brand.surfacePrimaryBackground
            )
            .frame(width: ProductMiniCard.Size.list.width)
        } else if let product = order.leadProduct {
            let issuer = (product.business ?? orderBusiness)?.issuer
            if let kind = product.cardKind {
                ProductMiniCard(kind: kind, issuer: issuer, artURL: product.imageURL, size: .list)
            } else if let image = product.imageURL {
                Avatar(name: product.name, url: image, thumbHash: product.imageThumbHash, size: 44, rounded: true)
                    .frame(width: ProductMiniCard.Size.list.width)
                    .accessibilityHidden(true)
            } else {
                ProductMiniCard(kind: .other, issuer: issuer, size: .list)
            }
        } else {
            ProductMiniCard(kind: .other, issuer: orderBusiness?.issuer, size: .list)
        }
    }

    private var spokenLabel: String {
        var parts = [order.title, whenLine]
        let payments = order.payments.map(\.spoken).filter { !$0.isEmpty }
        if !payments.isEmpty {
            parts.append(L10n.format(
                "orders.payment.paidWith %@",
                table: .orders,
                payments.formatted(.list(type: .and))
            ))
        }
        parts += order.tags.map(\.label)
        parts.append(order.total)
        return parts.joined(separator: ", ")
    }
}

/// How an order was paid, as one line of monochrome marks in the subdued
/// text colour: "[VISA] •••• 4242", "[gift card] •••• 1234", "In person";
/// a pass or membership as the business's small card (`ProductMiniCard`, as
/// everywhere) beside its name. Each mark sits centred on its words.
public struct OrderPaymentMarks: View {
    let payments: [OrderPayment]
    /// The order's business, for a pass whose product doesn't name its own.
    let issuer: ProductCardIssuer?

    public init(payments: [OrderPayment], issuer: ProductCardIssuer? = nil) {
        self.payments = payments
        self.issuer = issuer
    }

    public var body: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.sm) {
            ForEach(payments, id: \.self) { payment in
                mark(payment)
            }
        }
        .font(SessionsTypography.caption)
        .foregroundStyle(Color.sessionsSubduedText)
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func mark(_ payment: OrderPayment) -> some View {
        switch payment {
        case .card(let brand, let last4):
            PaymentCardLabel(brand: brand, last4: last4)
        case .giftCard(let last4):
            glyph("giftcard", last4.map { "•••• \($0)" } ?? L10n.string("orders.payment.giftCard", table: .orders))
                .monospacedDigit()
        case .product(let product):
            HStack(alignment: .center, spacing: 4) {
                ProductMiniCard(kind: product.cardKind ?? .pass, issuer: product.business?.issuer ?? issuer, size: .mark)
                Text(product.name ?? "")
            }
        case .inPerson:
            Text(L10n.string("orders.payment.inPerson", table: .orders))
        }
    }

    private func glyph(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 4) {
            Image(systemName: symbol).imageScale(.small)
            Text(text)
        }
    }
}

/// ``OrderRow``'s shape while a list loads.
public struct OrderRowSkeleton: View {
    public init() {}

    public var body: some View {
        HStack(alignment: .center, spacing: SessionsSpacing.md) {
            SkeletonView(cornerRadius: \.nested.sm)
                .frame(width: ProductMiniCard.Size.list.width, height: ProductMiniCard.Size.list.width / 1.586)
            VStack(alignment: .leading, spacing: 2) {
                SkeletonText(characters: 16, font: SessionsTypography.rowTitleStrong)
                SkeletonText(characters: 22, font: SessionsTypography.caption)
                SkeletonText(characters: 12, font: SessionsTypography.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SkeletonText(characters: 6, font: SessionsTypography.rowTitle)
        }
        .accessibilityHidden(true)
    }
}
