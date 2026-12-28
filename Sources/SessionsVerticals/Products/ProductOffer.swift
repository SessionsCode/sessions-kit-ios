import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// A catalog product as a buyer sees it — a pass, membership, gift card or
/// physical item — with everything its purchase sheet needs. Shared by the
/// white-label storefront and Sessions Go's business page.
public struct ProductOffer: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
        case pass
        case membership
        case giftCard
        case physical
        case other

        public init(typename: String) {
            switch typename {
            case "Pass": self = .pass
            case "Membership": self = .membership
            case "GiftCard": self = .giftCard
            case "PhysicalProduct": self = .physical
            default: self = .other
            }
        }
    }

    /// `ProductPurchaseRules.gifting`.
    public enum Gifting: String, Sendable, Hashable {
        case disabled, optional, required
    }

    public struct BillingCycle: Sendable, Hashable {
        public let interval: String
        public let count: Int

        public init(interval: String, count: Int) {
            self.interval = interval
            self.count = count
        }
    }

    public struct Expiration: Decodable, Sendable, Hashable {
        public let value: Int
        public let unit: String

        public init(value: Int, unit: String) {
            self.value = value
            self.unit = unit
        }
    }

    /// A challenge buying this signs the buyer up for (`Pass.challenges`).
    public struct IncludedChallenge: Sendable, Hashable {
        public let name: String
        /// Sessions to attend to complete it.
        public let sessionCount: Int
        public let endsAt: Date
        /// Its public page.
        public let url: URL?
        /// Its board lists members by the names they choose
        /// (`leaderboardNameDisplay: ALIAS`), so the checkout offers one.
        public let asksForAlias: Bool

        public init(name: String, sessionCount: Int, endsAt: Date, url: URL?, asksForAlias: Bool = false) {
            self.name = name
            self.sessionCount = sessionCount
            self.endsAt = endsAt
            self.url = url
            self.asksForAlias = asksForAlias
        }
    }

    public struct MemberPrice: Sendable, Hashable {
        public enum Mode: String, Sendable, Hashable {
            case fixed
            case amountOff
            case percentOff
        }

        public let name: String
        public let mode: Mode
        /// Cents for `fixed` / `amountOff`; a whole percentage for `percentOff`.
        public let amount: Int

        public init(name: String, mode: Mode, amount: Int) {
            self.name = name
            self.mode = mode
            self.amount = amount
        }
    }

    public let id: ID
    public let kind: Kind
    public let name: String
    public let description: String?
    public let imageURL: URL?
    public let price: Int
    public let effectivePrice: Int
    public let sessionCount: Int?
    public let billingCycle: BillingCycle?
    public let expiresAfter: Expiration?
    public let sessionsAccumulate: Bool
    public let soldOut: Bool
    public let fulfillmentInstructions: String?
    public let purchaseBlocks: [PurchaseBlock]
    /// The business-mode publishable key this product's checkout confirms
    /// with (`Product.stripePublishableKey`).
    public let stripePublishableKey: String
    /// A fixed expiry (`expiration.at`), when the product has one.
    public var expiresAt: Date?
    /// Whether a relative expiry counts from the buyer's first class
    /// (`clockStart: firstSession`) rather than from purchase.
    public var expiryCountsFromFirstSession: Bool
    /// When sign-up closes (`sale.endsAt`).
    public var saleEndsAt: Date?
    /// The activities a `selected`-scope pass or membership covers, as the
    /// server lists them for a storefront; nil when it covers everything.
    public var coveredActivities: [String]?
    /// What members pay (`memberPrices`), in composition order.
    public var memberPrices: [MemberPrice]
    /// Whether it can be bought for someone else.
    public var gifting: Gifting
    /// The challenges buying this signs the buyer up for — only the visible,
    /// public, unfinished ones (`Pass.challenges`).
    public var challenges: [IncludedChallenge]
    /// A first-purchase-only offer (`purchaseRules.introOffer`); the shop
    /// leads with these under "Start here".
    public var introOffer: Bool
    /// A membership's minimum commitment in billing intervals; nil for none
    /// and for other kinds.
    public var minimumBillingIntervals: Int?
    /// Whether the viewer can still buy intro offers here
    /// (`Business.viewerEligibleForIntroOffers`): false once they have bought
    /// from the business.
    public var introOfferEligible: Bool = true
    /// The product's photos beyond its featured image (`media`), for the
    /// sheet's gallery after the description.
    public var galleryURLs: [URL] = []

    public var isOnSale: Bool { effectivePrice < price }
    /// An intro offer the viewer has bought past: still listed, marked "For
    /// first-time visitors", and its sheet says why in place of Buy.
    public var isFirstTimeOnly: Bool { introOffer && !introOfferEligible }
    /// Nothing to buy: none left, or an intro offer that isn't the viewer's.
    public var isUnavailable: Bool { soldOut || isFirstTimeOnly }
    public var isRecurring: Bool { kind == .membership }

    public init(
        id: ID,
        kind: Kind,
        name: String,
        description: String?,
        imageURL: URL?,
        price: Int,
        effectivePrice: Int,
        sessionCount: Int?,
        billingCycle: BillingCycle?,
        expiresAfter: Expiration?,
        sessionsAccumulate: Bool,
        soldOut: Bool,
        fulfillmentInstructions: String?,
        purchaseBlocks: [PurchaseBlock],
        stripePublishableKey: String,
        expiresAt: Date? = nil,
        saleEndsAt: Date? = nil,
        coveredActivities: [String]? = nil,
        memberPrices: [MemberPrice] = [],
        gifting: Gifting = .disabled,
        challenges: [IncludedChallenge] = [],
        expiryCountsFromFirstSession: Bool = false,
        introOffer: Bool = false,
        minimumBillingIntervals: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.description = description
        self.imageURL = imageURL
        self.price = price
        self.effectivePrice = effectivePrice
        self.sessionCount = sessionCount
        self.billingCycle = billingCycle
        self.expiresAfter = expiresAfter
        self.sessionsAccumulate = sessionsAccumulate
        self.soldOut = soldOut
        self.fulfillmentInstructions = fulfillmentInstructions
        self.purchaseBlocks = purchaseBlocks
        self.stripePublishableKey = stripePublishableKey
        self.expiresAt = expiresAt
        self.saleEndsAt = saleEndsAt
        self.coveredActivities = coveredActivities
        self.memberPrices = memberPrices
        self.gifting = gifting
        self.challenges = challenges
        self.expiryCountsFromFirstSession = expiryCountsFromFirstSession
        self.introOffer = introOffer
        self.minimumBillingIntervals = minimumBillingIntervals
    }

    /// The storefront's order, as the web lists it: intro offers first, then
    /// passes, memberships, gift cards and the shop. Within each, the order
    /// the business set (the server's), never re-sorted by name.
    public static func storefrontOrder(_ offers: [ProductOffer]) -> [ProductOffer] {
        func rank(_ offer: ProductOffer) -> Int {
            if offer.introOffer { return 0 }
            switch offer.kind {
            case .pass: return 1
            case .membership: return 2
            case .giftCard: return 3
            default: return 4
            }
        }
        return offers.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }
}

/// A product node as the storefront queries select it. Both apps' business
/// queries select exactly these fields on `products { nodes { … } }`:
///
/// ```graphql
/// __typename id name price effectivePrice visibility description
/// stripePublishableKey
/// featuredImage { url(width: 600) }
/// purchasePageBlocks { id kind order required config }
/// purchaseRules { gifting introOffer }
/// sale { endsAt }
/// ... on Pass {
///   sessionCount expiration { after { value unit } at }
///   coveredActivities { id name } memberPrices { id name amountMode amount }
///   challenges { id name sessionCount endAt url { go } leaderboardEnabled leaderboardNameDisplay }
/// }
/// ... on Membership {
///   sessionCount billingCycle { interval count } sessionsAccumulate expiration { at }
///   minimumBillingIntervals
///   coveredActivities { id name } memberPrices { id name amountMode amount }
///   challenges { id name sessionCount endAt url { go } leaderboardEnabled leaderboardNameDisplay }
/// }
/// ... on PhysicalProduct { inventory allowOverselling soldOut fulfillmentInstructions }
/// ```
public struct ProductOfferNode: Decodable, Sendable {
    struct Expiration: Decodable, Sendable {
        struct After: Decodable, Sendable {
            let value: Int
            let unit: String
        }
        let after: After?
        let at: DateTime?
    }
    struct Sale: Decodable, Sendable { let endsAt: DateTime? }
    struct CoveredActivity: Decodable, Sendable { let id: ID; let name: String }
    struct MemberPrice: Decodable, Sendable {
        let id: ID
        let name: String
        let amountMode: String
        let amount: Int
    }
    struct BillingCycle: Decodable, Sendable { let interval: String; let count: Int }
    struct Image: Decodable, Sendable { let url: String? }
    struct PurchaseRules: Decodable, Sendable {
        let gifting: String
        /// Optional so a document that doesn't select it still decodes.
        let introOffer: Bool?
    }
    struct IncludedChallenge: Decodable, Sendable {
        struct Url: Decodable, Sendable { let go: String }
        let id: ID
        let name: String
        let sessionCount: Int
        let endAt: DateTime
        let url: Url
        /// Optional so a document that doesn't select them still decodes.
        let leaderboardEnabled: Bool?
        let leaderboardNameDisplay: String?
    }

    let __typename: String
    let id: ID
    let name: String
    let price: Int
    let sessionCount: Int?
    let visibility: String?
    let effectivePrice: Int?
    let description: String?
    let stripePublishableKey: String
    let featuredImage: Image?
    /// Optional so a document that doesn't select it still decodes.
    let media: [Image]?
    let purchasePageBlocks: [PurchaseBlockData]?
    let purchaseRules: PurchaseRules?
    let expiration: Expiration?
    let clockStart: String?
    let sale: Sale?
    let coveredActivities: [CoveredActivity]?
    let memberPrices: [MemberPrice]?
    let challenges: [IncludedChallenge]?
    let billingCycle: BillingCycle?
    let minimumBillingIntervals: Int?
    let sessionsAccumulate: Bool?
    let inventory: Int?
    let allowOverselling: Bool?
    let soldOut: Bool?
    let fulfillmentInstructions: String?

    /// The product as the storefront offers it to a viewer who can (or, with
    /// `introOfferEligible` false, no longer can) buy intro offers; nil for
    /// one the business hasn't made visible.
    public func offer(introOfferEligible: Bool) -> ProductOffer? {
        guard var offer = self.offer else { return nil }
        offer.introOfferEligible = introOfferEligible
        return offer
    }

    /// The product as the storefront offers it, or nil for one the business
    /// hasn't made visible.
    public var offer: ProductOffer? {
        guard visibility == nil || visibility == "visible" else { return nil }
        let minimumTerm = ProductOffer.minimumTerm(
            minimumBillingIntervals,
            cycle: billingCycle.map { .init(interval: $0.interval, count: $0.count) }
        )
        return ProductOffer(
            id: id,
            kind: ProductOffer.Kind(typename: __typename),
            name: name,
            description: description,
            imageURL: featuredImage?.url.flatMap(URL.init(string:)),
            price: price,
            effectivePrice: effectivePrice ?? price,
            sessionCount: sessionCount,
            billingCycle: billingCycle.map { .init(interval: $0.interval, count: $0.count) },
            expiresAfter: expiration?.after.map { .init(value: $0.value, unit: $0.unit) },
            sessionsAccumulate: sessionsAccumulate ?? false,
            soldOut: soldOut ?? false,
            fulfillmentInstructions: fulfillmentInstructions,
            purchaseBlocks: (purchasePageBlocks ?? []).map { PurchaseBlock(data: $0, minimumTerm: minimumTerm) },
            stripePublishableKey: stripePublishableKey,
            expiresAt: expiration?.at?.date,
            saleEndsAt: sale?.endsAt?.date,
            // The server sends only public activities and live member
            // prices, so nothing staff-only reaches the app.
            coveredActivities: coveredActivities.map { $0.map(\.name) },
            memberPrices: (memberPrices ?? []).compactMap { price in
                ProductOffer.MemberPrice.Mode(rawValue: price.amountMode).map {
                    .init(name: price.name, mode: $0, amount: price.amount)
                }
            },
            gifting: purchaseRules.flatMap { ProductOffer.Gifting(rawValue: $0.gifting) } ?? .disabled,
            challenges: (challenges ?? []).map {
                .init(
                    name: $0.name,
                    sessionCount: $0.sessionCount,
                    endsAt: $0.endAt.date,
                    url: URL(string: $0.url.go),
                    asksForAlias: $0.leaderboardEnabled == true && $0.leaderboardNameDisplay == "ALIAS"
                )
            },
            expiryCountsFromFirstSession: clockStart == "firstSession",
            introOffer: purchaseRules?.introOffer ?? false,
            minimumBillingIntervals: minimumBillingIntervals
        ).withGallery(galleryURLs)
    }

    /// The photos after the featured one, which is already the card's face.
    var galleryURLs: [URL] {
        // Sized copies of one upload differ only in their query.
        func base(_ url: String?) -> String? { url?.split(separator: "?").first.map(String.init) }
        let featured = base(featuredImage?.url)
        return (media ?? []).compactMap { image in
            guard let url = image.url, base(url) != featured else { return nil }
            return URL(string: url)
        }
    }
}

// MARK: - Display

/// The one-line description under a product's name, worded as the web's
/// storefront words it (`productPresentation.ts`).
public enum ProductFormat {
    /// "10 classes" (or "Unlimited classes") for a pass; "4 classes per month", "Unlimited classes"
    /// or — for a multi-unit cycle, which has no natural phrasing — "4 credits
    /// per cycle" for a membership, in the business's `vocabulary`; a physical
    /// item's pickup details. Nil for a gift card, whose name already says
    /// what it is.
    public static func detail(_ product: ProductOffer, vocabulary: BusinessVocabulary = .general) -> String? {
        switch product.kind {
        case .pass:
            // No count is an unlimited pass.
            return product.sessionCount.map(vocabulary.productSessionCount) ?? vocabulary.productUnlimitedSessions
        case .membership:
            guard let cycle = product.billingCycle else { return product.sessionCount.map(vocabulary.productSessionCount) }
            guard let count = product.sessionCount else { return vocabulary.productUnlimitedSessions }
            if cycle.count != 1 {
                return String(localized: "products.creditsPerCycle \(count)", bundle: .module)
            }
            return vocabulary.productSessionsPerPeriod(count, period: period(cycle))
        case .physical:
            return product.fulfillmentInstructions?.nilIfBlank
        case .giftCard, .other:
            return nil
        }
    }

    /// "month" / "3 months" — the web's `perMonth`, for "/month" and "per month".
    public static func period(_ cycle: ProductOffer.BillingCycle) -> String {
        switch cycle.interval {
        case "weeks", "week":
            return String(localized: "products.perWeek \(cycle.count)", bundle: .module)
        case "years", "year":
            return String(localized: "products.perYear \(cycle.count)", bundle: .module)
        default:
            return String(localized: "products.perMonth \(cycle.count)", bundle: .module)
        }
    }

    /// "$40/month", "$90/3 months": a membership's price with its cadence, the
    /// web's `billingCadence`.
    public static func priceWithCadence(_ price: String, _ product: ProductOffer) -> String {
        guard product.isRecurring, let cycle = product.billingCycle else { return price }
        return String(format: L10n.string("products.priceCadence %@ %@"), price, period(cycle))
    }

    /// `price` as VoiceOver says it: a membership's "$149.00 per month",
    /// never "slash month"; anything else the price itself.
    public static func spokenWithCadence(_ price: String, _ product: ProductOffer) -> String {
        guard product.isRecurring, let cycle = product.billingCycle else { return price }
        return "\(price) \(L10n.string("shop.perPeriod \(period(cycle))", table: .commerce))"
    }

    /// Whether a membership checkout's amount carries its period
    /// ("$168.37/month"): only while today's charge is what renews. A gift
    /// card or discount comes off the first period alone, so "$30/month"
    /// would misquote a $50 renewal. The web's `primaryActionPayAmount`.
    public static func checkoutAmountCarriesPeriod(
        _ product: ProductOffer,
        isGift: Bool,
        preview: ProductCheckoutPreview?
    ) -> Bool {
        guard product.isRecurring, !isGift else { return false }
        guard let preview else { return true }
        return preview.discount <= 0 && preview.giftCard <= 0
    }

    /// The checkout bar's recurring line under its total, for a membership
    /// the buyer subscribes to: once a gift card or discount has taken
    /// today's charge below what renews, that renewal: "Then $50/month".
    /// Nil otherwise: the total already says "$168.37/month", and the
    /// period is said once. The web's `checkoutBarDetail`.
    public static func checkoutRecurringLine(
        _ product: ProductOffer,
        isGift: Bool,
        preview: ProductCheckoutPreview?,
        renewalPrice: String,
        taxNote: String? = nil
    ) -> String? {
        guard product.isRecurring, !isGift, product.billingCycle != nil,
              !checkoutAmountCarriesPeriod(product, isGift: isGift, preview: preview) else { return nil }
        let renewal = priceWithCadence(renewalPrice, product)
        return String(
            format: L10n.string("checkout.renewsThen %@", table: .products),
            taxNote.map { "\(renewal) \($0)" } ?? renewal
        )
    }
}

/// The terms a buyer weighs before paying, as label/value rows for the
/// product sheet: expiry, when sign-up closes, which activities the credits
/// cover, guest use, and a row per member price. Mirrors the web product
/// sheet's rows (`productTermsRows` in `PublicPurchaseModel.ts`).
public enum ProductTerms {
    public struct Row: Hashable, Sendable {
        public let label: String
        public let value: String
        /// A smaller line under the value, when the value needs one.
        public var detail: String? = nil
        /// A price before an offer lowered it, struck through ahead of the value.
        public var struckValue: String? = nil
        /// A muted note set after the value on its line: a price's "+ tax".
        public var note: String? = nil
    }

    public static func rows(
        _ product: ProductOffer,
        timeZone: TimeZone = .current,
        now: Date = .now,
        currencyCode: String = "CAD"
    ) -> [Row] {
        let money = { Money.format($0, currencyCode: currencyCode) }
        // The challenges it comes with lead: buying it signs the buyer up.
        var rows: [Row] = product.challenges.map { challenge in
            Row(
                label: L10n.string("products.terms.challenge"),
                value: challenge.name,
                detail: L10n.string("products.terms.challengeDetail \(challenge.sessionCount) \(date(challenge.endsAt, timeZone: timeZone, now: now))")
            )
        }

        if let at = product.expiresAt {
            rows.append(Row(label: L10n.string("products.terms.expiry"), value: date(at, timeZone: timeZone, now: now)))
        } else if product.kind == .pass, let after = product.expiresAfter {
            rows.append(Row(
                label: L10n.string("products.terms.expiry"),
                value: String(
                    format: L10n.string(product.expiryCountsFromFirstSession
                        ? "products.terms.afterFirstSession %@"
                        : "products.terms.afterPurchase %@"),
                    duration(after)
                )
            ))
        }

        if let endsAt = product.saleEndsAt, endsAt > now {
            rows.append(Row(label: L10n.string("products.terms.saleEnds"), value: date(endsAt, timeZone: timeZone, now: now)))
        }

        if let activities = product.coveredActivities, !activities.isEmpty {
            rows.append(Row(label: L10n.string("products.terms.goodFor"), value: activities.formatted(.list(type: .and))))
        }

        // A pass's credits pay for any seat the holder books, a friend's
        // included; a membership's guest allowance is its own counter.
        if product.kind == .pass, let count = product.sessionCount, count > 1 {
            rows.append(Row(label: L10n.string("products.terms.guests"), value: L10n.string("products.terms.guestsValue")))
        }

        // A row per tier so none wraps in half; fixed prices dearest first,
        // so the tiers read up the membership ladder.
        let fixed = product.memberPrices.filter { $0.mode == .fixed }.sorted { $0.amount > $1.amount }
        let adjustments = product.memberPrices.filter { $0.mode != .fixed }
        for price in fixed + adjustments {
            let value: String
            switch price.mode {
            case .fixed:
                value = money(price.amount)
            case .amountOff:
                value = String(format: L10n.string("products.terms.amountOff %@"), money(price.amount))
            case .percentOff:
                value = String(format: L10n.string("products.terms.percentOff %lld"), price.amount)
            }
            rows.append(Row(label: price.name, value: value))
        }

        return rows
    }

    /// "October 31", with the year only when it isn't this one.
    public static func date(_ date: Date, timeZone: TimeZone, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = SessionsDateFormat.style(timeZone: timeZone).month(.wide).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        return date.formatted(style)
    }

    /// "6 months", "2 weeks", "10 days".
    public static func duration(_ expiration: ProductOffer.Expiration) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        var components = DateComponents()
        switch expiration.unit {
        case "months":
            formatter.allowedUnits = .month
            components.month = expiration.value
        case "weeks":
            formatter.allowedUnits = .weekOfMonth
            components.weekOfMonth = expiration.value
        default:
            formatter.allowedUnits = .day
            components.day = expiration.value
        }
        return formatter.string(from: components) ?? "\(expiration.value) \(expiration.unit)"
    }
}

extension ProductOffer {
    func withGallery(_ urls: [URL]) -> ProductOffer {
        var offer = self
        offer.galleryURLs = urls
        return offer
    }

    /// A membership's minimum commitment in its cycle's unit ("4 months"), or
    /// nil when it has none — what the default agreement names in place of
    /// "cancel anytime".
    public var minimumTerm: String? {
        Self.minimumTerm(minimumBillingIntervals, cycle: billingCycle)
    }

    static func minimumTerm(_ minimumBillingIntervals: Int?, cycle: BillingCycle?) -> String? {
        guard let cycle, let minimum = minimumBillingIntervals, minimum > 1 else { return nil }
        return ShopWording.termLabel(minimum, cycle: cycle)
    }
}

/// What the product sheet says about a product before its checkout fields —
/// what the web's `PublicProductSheet` shows: whose it is ("Membership for
/// Harbour Yoga Downtown") and the facts (Price, Sessions, then the terms).
public enum ProductOverview {
    /// "Membership for …", "Pass for …", "Product by …", "Gift card for …" —
    /// the web's `*Subheading`.
    public static func subheading(_ product: ProductOffer, sellerName: String) -> String {
        switch product.kind {
        case .membership: return L10n.format("products.overview.membershipFor %@", sellerName)
        case .pass: return L10n.format("products.overview.passFor %@", sellerName)
        case .physical, .other: return L10n.format("products.overview.productBy %@", sellerName)
        case .giftCard: return L10n.format("products.overview.giftCardFor %@", sellerName)
        }
    }

    /// Price first, then what the credits come to, then ``ProductTerms``'
    /// rows: the web's detail `SummaryGrid`. `money` says a zero as "Free"
    /// (the seller's `moneyOrFree`).
    public static func rows(
        _ product: ProductOffer,
        vocabulary: BusinessVocabulary = .general,
        timeZone: TimeZone = .current,
        now: Date = .now,
        currencyCode: String = "CAD",
        taxNote: String? = nil,
        money: (Int) -> String
    ) -> [ProductTerms.Row] {
        var rows = [ProductTerms.Row(
            label: L10n.string("products.overview.price"),
            value: ProductFormat.priceWithCadence(money(product.effectivePrice), product),
            // "Minimum 4 months" under a membership's price, as the price
            // board says it.
            detail: product.minimumTerm.map { L10n.string("shop.minimumTerm \($0)", table: .commerce) },
            struckValue: product.isOnSale ? money(product.price) : nil,
            // "+ tax" after "$150/month" when checkout adds it.
            note: taxNote
        )]
        if let sessions = sessionsValue(product, vocabulary: vocabulary) {
            // A pack of several says what each visit comes to ("$33.80/class"),
            // as its price board row does; never for a free one.
            var perSession: String?
            if product.kind == .pass, let count = product.sessionCount, count > 1, product.effectivePrice > 0 {
                perSession = vocabulary.productPerSessionPrice(money(Int((Double(product.effectivePrice) / Double(count)).rounded())))
            }
            rows.append(ProductTerms.Row(label: L10n.string("products.overview.sessions"), value: sessions, detail: perSession))
        }
        rows += ProductTerms.rows(product, timeZone: timeZone, now: now, currencyCode: currencyCode)
        return rows
    }

    /// "10 classes" or "Unlimited classes" for a pass; "8 per month", "8 per
    /// month (accumulates)" or "Unlimited per month" for a membership; nil for
    /// anything else.
    static func sessionsValue(_ product: ProductOffer, vocabulary: BusinessVocabulary) -> String? {
        switch product.kind {
        case .pass:
            return product.sessionCount.map(vocabulary.productSessionCount) ?? vocabulary.productUnlimitedSessions
        case .membership:
            guard let cycle = product.billingCycle else {
                return product.sessionCount.map(vocabulary.productSessionCount)
            }
            let period = ProductFormat.period(cycle)
            guard let count = product.sessionCount else {
                return L10n.format("products.overview.unlimitedPer %@", period)
            }
            return product.sessionsAccumulate
                ? L10n.string("products.overview.perCycleAccumulating \(count) \(period)")
                : L10n.string("products.overview.perCycle \(count) \(period)")
        case .physical, .giftCard, .other:
            return nil
        }
    }
}
