import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// What a product's card draws and how its sheet frames the price — the
/// parts drawn rather than listed, worked out as the web's
/// `ProductCardDetails` (`PublicPurchaseModel.ts`): a counted pass's
/// punches and its stub's expiry, a membership's allowance and billing, the
/// quiet notes beside the price, and the detail rows that are left once the
/// card and name have said their part.
public struct ProductSheetFacts: Sendable, Hashable {
    /// A counted pass's visits, one punch each (2–20); nil otherwise.
    public let punches: Int?
    /// "Expires" / "Jun 3, 2027", or "Valid for" / "6 months" when it
    /// counts from the first visit; a pass's stub only.
    public let expiresLabel: String?
    public let expiresValue: String?
    /// The quiet line under the price: "$39.50/class", "+ tax".
    public let priceNotes: [String]
    /// The name already says the count ("10 Class Package"), so the card
    /// and the details leave it out.
    public let nameCarriesCount: Bool

    public init(
        _ product: ProductOffer,
        seller: ProductSeller,
        vocabulary: BusinessVocabulary,
        now: Date = .now
    ) {
        let sessions = product.sessionCount
        nameCarriesCount = sessions.map { Self.name(product.name, carries: $0) } ?? false
        var notes: [String] = []
        let tax = seller.taxNote(for: product)
        guard product.kind == .pass else {
            punches = nil
            expiresLabel = nil
            expiresValue = nil
            priceNotes = tax.map { [$0] } ?? []
            return
        }
        if let sessions, sessions > 1, product.effectivePrice > 0 {
            let each = Int((Double(product.effectivePrice) / Double(sessions)).rounded())
            notes.append(vocabulary.productPerSessionPrice(seller.listPrice(each)))
        }
        if let tax { notes.append(tax) }
        priceNotes = notes
        punches = sessions.flatMap { $0 > 1 && $0 <= 20 ? $0 : nil }
        let expires = L10n.string("card.expires", table: .products)
        if let at = product.expiresAt {
            expiresLabel = expires
            expiresValue = Self.shortDate(at, timeZone: seller.timeZone)
        } else if let after = product.expiresAfter {
            if product.expiryCountsFromFirstSession {
                expiresLabel = L10n.string("card.validFor", table: .products)
                expiresValue = ProductTerms.duration(after)
            } else {
                expiresLabel = expires
                expiresValue = Self.shortDate(Self.adding(after, to: now), timeZone: seller.timeZone)
            }
        } else {
            expiresLabel = nil
            expiresValue = nil
        }
    }

    /// Whether `name` holds `count` as a number of its own ("10 Class
    /// Package" holds 10; "100 Club" doesn't hold 10).
    static func name(_ name: String, carries count: Int) -> Bool {
        name.range(of: "(^|\\D)\(count)(\\D|$)", options: .regularExpression) != nil
    }

    static func shortDate(_ date: Date, timeZone: TimeZone) -> String {
        date.formatted(SessionsDateFormat.style(timeZone: timeZone).month(.abbreviated).day().year())
    }

    static func adding(_ expiration: ProductOffer.Expiration, to date: Date) -> Date {
        var components = DateComponents()
        switch expiration.unit {
        case "months": components.month = expiration.value
        case "weeks": components.weekOfYear = expiration.value
        default: components.day = expiration.value
        }
        return Calendar.current.date(byAdding: components, to: date) ?? date
    }
}

extension ProductOffer.Kind {
    var cardKind: ProductCardKind {
        switch self {
        case .pass: .pass
        case .membership: .membership
        case .giftCard: .giftCard
        case .physical, .other: .other
        }
    }

    /// "Pass", "Membership", "Gift card" — the card's small caps.
    var cardLabel: String? {
        switch self {
        case .pass: L10n.string("card.kind.pass", table: .products)
        case .membership: L10n.string("card.kind.membership", table: .products)
        case .giftCard: L10n.string("card.kind.giftCard", table: .products)
        case .physical, .other: nil
        }
    }

    /// What the About row says a bought product is when nothing else
    /// describes it: the card's kind, or "Product" for goods (the web's
    /// `kindPhysical`, which the card itself leaves unlabelled).
    var aboutFallback: String {
        switch self {
        case .pass, .membership, .giftCard: cardLabel ?? ""
        case .physical, .other: L10n.string("about.kind.physical", table: .products)
        }
    }

    /// "About this pass", over the product's details once it's bought.
    var aboutHeading: String {
        switch self {
        case .pass: L10n.string("about.pass", table: .products)
        case .membership: L10n.string("about.membership", table: .products)
        case .giftCard: L10n.string("about.giftCard", table: .products)
        case .physical, .other: L10n.string("about.physical", table: .products)
        }
    }
}

/// A product offered for sale as its card: the punches it opens with, its
/// stub's expiry, a membership's allowance and how it bills, a gift card's
/// value.
struct ProductOfferCard: View {
    let product: ProductOffer
    let seller: ProductSeller
    @Environment(\.businessVocabulary) private var vocabulary
    @Environment(VerticalsHost.self) private var host

    var body: some View {
        let facts = ProductSheetFacts(product, seller: seller, vocabulary: vocabulary)
        ProductCardFace(
            name: product.name,
            kind: product.kind.cardKind,
            kindLabel: product.kind.cardLabel,
            issuer: ProductCardIssuer(name: seller.name, iconURL: host.absolute(seller.iconURL)),
            artURL: host.absolute(product.imageURL),
            ticket: product.kind == .pass && (facts.punches != nil || facts.expiresValue != nil)
                ? ProductCardTicket(punches: facts.punches, expiresLabel: facts.expiresLabel, expiresValue: facts.expiresValue)
                : nil,
            meta: meta(facts),
            footNote: product.kind == .membership ? product.billingCycle.map(ShopWording.billedNote) : nil,
            footValue: product.kind == .giftCard ? seller.listPrice(product.effectivePrice) : nil
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([product.kind.cardLabel, product.name].compactMap { $0 }.joined(separator: ", "))
    }

    /// The allowance under the name — a membership's "8 classes per month"
    /// unless its name says it, an unlimited pass's "Unlimited classes".
    private func meta(_ facts: ProductSheetFacts) -> [String] {
        switch product.kind {
        case .membership where !facts.nameCarriesCount:
            return ProductFormat.detail(product, vocabulary: vocabulary).map { [$0] } ?? []
        case .pass where product.sessionCount == nil:
            return [vocabulary.productUnlimitedSessions]
        default:
            return []
        }
    }
}

extension VerticalsHost {
    /// `url` resolved against the web origin: the API sends images
    /// host-relative (`/assets/images/…`), which an image view can't load.
    func absolute(_ url: URL?) -> URL? {
        guard let url else { return nil }
        guard url.scheme == nil else { return url }
        return URL(string: url.relativeString, relativeTo: webOrigin)?.absoluteURL
    }
}
