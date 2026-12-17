import Foundation
import Observation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// The card a membership renews on, as `EntitlementSubscription.card` reports it.
public struct SubscriptionCard: Decodable, Sendable, Hashable {
    public let brand: String?
    public let last4: String?

    public init(brand: String?, last4: String?) {
        self.brand = brand
        self.last4 = last4
    }

    /// "Visa •••• 4242", in the form the saved-cards list uses.
    public var display: String {
        let brandText = (brand ?? "Card").capitalized
        guard let last4 else { return brandText }
        return "\(brandText) •••• \(last4)"
    }
}

/// Something the viewer bought and owns — a pass, membership, gift card or
/// physical item (`Me.entitlements`). Shared by the white-label account and
/// Sessions Go's cross-business purchases list.
public struct OwnedProduct: Identifiable, Sendable, Hashable {
    public typealias Kind = ProductOffer.Kind

    public let id: ID
    public let kind: Kind
    public let name: String
    public let price: Int
    public let status: String
    public let sessionsRemaining: Int?
    /// Credits the pass or membership opened with. Null is unlimited.
    public let totalSessions: Int?
    public let balanceRemaining: Int?
    public let expiresAt: DateTime?
    public let currentPeriodEnd: DateTime?
    public let giftCardCode: String?
    public let cancellationAt: DateTime?
    public let billingIssue: String?
    public let billingInterval: String?
    /// The card the next renewal charges. Memberships only.
    public let card: SubscriptionCard?
    /// The business it was bought from — shown on each row where the list
    /// spans businesses.
    public var businessName: String?
    public var businessHandle: String?
    /// The business's icon, for the row's avatar where the list spans businesses.
    public var businessIconURL: URL?
    public var purchasedAt: DateTime?
    /// What the order it was bought on still owes, in subunits; nil or 0 when
    /// paid in full.
    public var balanceDue: Int?
    /// Set when the viewer bought it for somebody else (`PurchaseItem.gift`).
    public var gift: PurchaseGift?
    /// A membership's hold, while one is running or still to come: its line
    /// takes the place of "Renews …".
    public var hold: EntitlementHoldPeriod?
    /// The bookings it has paid for, not counting cancelled ones — what an
    /// unlimited pass, with no balance to run down, says instead.
    public var sessionsUsed: Int?
    /// The product's own art, its card's face (`featuredImage`).
    public var artURL: URL?
    /// The issuing business's accent, its card's face where there's no art.
    public var businessAccentHex: String?
    /// A gift card someone has added to their account (`redeemedBy`): its
    /// code is spent, so it no longer shows as a QR code to hand on.
    public var isRedeemed: Bool

    public init(
        id: ID,
        kind: Kind,
        name: String,
        price: Int,
        status: String,
        sessionsRemaining: Int?,
        totalSessions: Int?,
        balanceRemaining: Int?,
        expiresAt: DateTime?,
        currentPeriodEnd: DateTime?,
        giftCardCode: String?,
        cancellationAt: DateTime?,
        billingIssue: String?,
        billingInterval: String?,
        card: SubscriptionCard?,
        businessName: String? = nil,
        businessHandle: String? = nil,
        businessIconURL: URL? = nil,
        purchasedAt: DateTime? = nil,
        balanceDue: Int? = nil,
        gift: PurchaseGift? = nil,
        hold: EntitlementHoldPeriod? = nil,
        sessionsUsed: Int? = nil,
        artURL: URL? = nil,
        businessAccentHex: String? = nil,
        isRedeemed: Bool = false
    ) {
        self.isRedeemed = isRedeemed
        self.artURL = artURL
        self.businessAccentHex = businessAccentHex
        self.id = id
        self.kind = kind
        self.name = name
        self.price = price
        self.status = status
        self.sessionsRemaining = sessionsRemaining
        self.totalSessions = totalSessions
        self.balanceRemaining = balanceRemaining
        self.expiresAt = expiresAt
        self.currentPeriodEnd = currentPeriodEnd
        self.giftCardCode = giftCardCode
        self.cancellationAt = cancellationAt
        self.billingIssue = billingIssue
        self.billingInterval = billingInterval
        self.card = card
        self.businessName = businessName
        self.businessHandle = businessHandle
        self.businessIconURL = businessIconURL
        self.purchasedAt = purchasedAt
        self.balanceDue = balanceDue
        self.gift = gift
        self.hold = hold
        self.sessionsUsed = sessionsUsed
    }

    public var isMembership: Bool { kind == .membership }

    /// An unlimited pass, by what it holds (no balance) — never by the
    /// product's current count, which can change after the sale.
    public var isUnlimitedPass: Bool {
        PassHolding.isUnlimited(isPass: kind == .pass, creditsRemaining: sessionsRemaining)
    }

    /// What an unlimited pass says where a pack says "8 sessions left", as
    /// the web's purchase page does: "Unlimited" until it has paid for a
    /// booking, then "3 sessions used". Nil for anything else.
    public var unlimitedLine: String? {
        guard isUnlimitedPass else { return nil }
        guard let used = sessionsUsed, used > 0 else { return L10n.string("purchases.unlimited") }
        return L10n.string("purchases.sessionsUsed \(used)")
    }

    /// Fraction of credits consumed, when the pass has a finite allotment.
    /// Derived from the product's own count rather than a spent tally: an
    /// entitlement states what is left, not what has gone.
    public var consumedFraction: Double? {
        guard let remaining = sessionsRemaining, let total = totalSessions, total > 0 else {
            return nil
        }
        return Double(max(0, total - remaining)) / Double(total)
    }

    /// Still usable — what the account's "Active passes" counts, the web's
    /// `isUsablePurchase`: a gift card with balance left; a pass or
    /// membership in a current status (including one with a payment to sort
    /// out); or a cancelled or spent membership whose paid period hasn't ended.
    public func isUsable(now: Date = .now) -> Bool {
        switch kind {
        case .giftCard:
            return (balanceRemaining ?? 0) > 0
        case .pass, .membership:
            if Self.currentStatuses.contains(status) { return true }
            if kind == .membership, status == "exhausted" || status == "cancelled",
               let end = currentPeriodEnd?.date {
                return end > now
            }
            return false
        case .physical, .other:
            return false
        }
    }

    static let currentStatuses: Set<String> = ["active", "pastDue", "paymentActionRequired", "unpaid", "incomplete"]

    /// A live membership that can still be cancelled, resumed or re-carded.
    public var isManageableMembership: Bool {
        isMembership && !["cancelled", "expired", "exhausted", "redeemed", "awaitingClaim"].contains(status)
    }
}

/// Everything the viewer owns, across every business.
///
/// `includeInactive` keeps a spent pass or a cancelled membership on the list,
/// the way the web's purchases page shows them.
struct MyEntitlementsQuery: CachedGraphQLOperation {
    static let operationName = "MyEntitlements"
    static let document = """
    query MyEntitlements {
      me {
        entitlements(includeInactive: true) {
          id
          status
          createdAt
          creditsRemaining
          balanceRemaining
          expiresAt
          currentPeriodEnd
          giftCardCode
          redeemedBy { id }
          hold { from until }
          subscription {
            cancelsAt
            billingIssue
            card { brand last4 }
          }
          product {
            __typename
            name
            price
            featuredImage { url(width: 600) }
            ... on Pass { sessionCount }
            ... on Membership {
              sessionCount
              billingCycle { interval count }
            }
          }
          owner {
            business { handle name brand { icon { url thumbhash } colors { accent { value } } } }
          }
          purchaseItem {
            id
            gift { id recipientName recipientEmail message scheduledSendAt sentAt claimedAt keptByBuyer awaitingClaim }
            # What the order it was bought on still owes, for the list's money line.
            purchase { balanceDue }
          }
          # What it has paid for: an unlimited pass counts these ("3 sessions
          # used") where a pack counts down its balance.
          bookings { status }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            let entitlements: [Entitlement]
        }
        struct Entitlement: Decodable, Sendable {
            struct Subscription: Decodable, Sendable {
                let cancelsAt: DateTime?
                let billingIssue: String?
                let card: SubscriptionCard?
            }
            struct Product: Decodable, Sendable {
                struct BillingCycle: Decodable, Sendable { let interval: String }
                struct Image: Decodable, Sendable { let url: String? }
                let __typename: String
                /// Optional so a cache written before it was asked still decodes.
                let featuredImage: Image?
                let name: String?
                let price: Int
                let sessionCount: Int?
                let billingCycle: BillingCycle?
            }
            struct Owner: Decodable, Sendable {
                struct Business: Decodable, Sendable {
                    struct Brand: Decodable, Sendable {
                        struct Icon: Decodable, Sendable { let url: String? }
                        struct Colors: Decodable, Sendable {
                            struct Accent: Decodable, Sendable { let value: String }
                            let accent: Accent
                        }
                        let icon: Icon?
                        /// Optional so a cache written before it was asked still decodes.
                        let colors: Colors?
                    }
                    let handle: String
                    let name: String
                    let brand: Brand?
                }
                let business: Business
            }
            struct PurchaseItem: Decodable, Sendable {
                struct Purchase: Decodable, Sendable { let balanceDue: Int }
                let id: ID
                let gift: PurchaseGift?
                /// Nil from a cache written before it was asked.
                let purchase: Purchase?
            }
            struct Booking: Decodable, Sendable { let status: String }
            struct RedeemedBy: Decodable, Sendable { let id: ID }
            let id: ID
            let status: String
            let createdAt: DateTime?
            let creditsRemaining: Int?
            let balanceRemaining: Int?
            let expiresAt: DateTime?
            let currentPeriodEnd: DateTime?
            let giftCardCode: String?
            /// Optional so a cache written before it was asked still decodes.
            let redeemedBy: RedeemedBy?
            let hold: EntitlementHoldPeriod?
            let subscription: Subscription?
            let product: Product
            let owner: Owner
            let purchaseItem: PurchaseItem?
            /// Nil from a cache written before it was asked.
            let bookings: [Booking]?

            /// `origin` resolves the host-relative icon URL the API sends.
            func owned(origin: URL) -> OwnedProduct {
                OwnedProduct(
                    id: id,
                    kind: .init(typename: product.__typename),
                    name: product.name ?? L10n.string("products.product"),
                    price: product.price,
                    status: status,
                    sessionsRemaining: creditsRemaining,
                    totalSessions: product.sessionCount,
                    balanceRemaining: balanceRemaining,
                    expiresAt: expiresAt,
                    currentPeriodEnd: currentPeriodEnd,
                    giftCardCode: giftCardCode,
                    cancellationAt: subscription?.cancelsAt,
                    billingIssue: subscription?.billingIssue,
                    billingInterval: product.billingCycle?.interval,
                    card: subscription?.card,
                    businessName: owner.business.name,
                    businessHandle: owner.business.handle,
                    businessIconURL: owner.business.brand?.icon?.url
                        .flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
                    purchasedAt: createdAt,
                    balanceDue: purchaseItem?.purchase?.balanceDue,
                    gift: purchaseItem?.gift,
                    hold: hold,
                    sessionsUsed: bookings.map { $0.filter { $0.status != "cancelled" }.count },
                    artURL: product.featuredImage?.url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL },
                    businessAccentHex: owner.business.brand?.colors?.accent.value,
                    isRedeemed: redeemedBy != nil
                )
            }
        }
        let me: Me?
    }

    let variables = Variables()
}

/// Loads the viewer's purchases for the shared purchases list.
@MainActor
@Observable
public final class OwnedProductsModel {
    public private(set) var status: LoadStatus<[OwnedProduct]> = .idle

    private let host: VerticalsHost
    /// Limits the list to one business, for a white-label app.
    private let businessHandle: String?

    public init(host: VerticalsHost, businessHandle: String? = nil) {
        self.host = host
        self.businessHandle = businessHandle
        // Opens on the purchases as they were last time; `load` refreshes them.
        if let cached = host.client.cached(MyEntitlementsQuery()) {
            status = .loaded(Self.owned(from: cached, businessHandle: businessHandle, origin: host.webOrigin))
        }
    }

    public func load() async {
        if case .loaded = status {} else { status = .loading }
        do {
            let result = try await host.client.run(MyEntitlementsQuery())
            status = .loaded(Self.owned(from: result, businessHandle: businessHandle, origin: host.webOrigin))
        } catch {
            if error.isCancellation {
                if case .loading = status { status = .idle }
                return
            }
            // A failed refresh keeps the purchases already on screen.
            if case .loaded = status { return }
            status = .failed(error.userFacingMessage)
        }
    }

    static func owned(from data: MyEntitlementsQuery.Data, businessHandle: String?, origin: URL) -> [OwnedProduct] {
        sorted((data.me?.entitlements ?? [])
            .filter { businessHandle == nil || $0.owner.business.handle == businessHandle }
            .map { $0.owned(origin: origin) })
    }

    /// Live things first, then by when they run out — the soonest first.
    static func sorted(_ products: [OwnedProduct]) -> [OwnedProduct] {
        products.sorted { a, b in
            let aLive = PurchaseStatus.isLive(a.status)
            let bLive = PurchaseStatus.isLive(b.status)
            if aLive != bLive { return aLive }
            return (a.expiresAt?.date ?? .distantFuture) < (b.expiresAt?.date ?? .distantFuture)
        }
    }
}

extension OwnedProduct {
    /// This purchase as the viewer's entitlements now have it, for a detail
    /// screen to reload itself after an action changed it. Nil when it is no
    /// longer among them.
    static func reload(_ id: ID, host: VerticalsHost) async throws -> OwnedProduct? {
        let result = try await host.client.run(MyEntitlementsQuery())
        return result.me?.entitlements.first { $0.id == id }?.owned(origin: host.webOrigin)
    }
}

/// Localized labels and tones for an `EntitlementStatus`.
public enum PurchaseStatus {
    public static func label(_ raw: String) -> String {
        switch raw {
        case "active": return L10n.string("purchases.status.active")
        case "pastDue", "unpaid", "incomplete", "paymentActionRequired": return L10n.string("purchases.status.paymentDue")
        case "expired": return L10n.string("purchases.status.expired")
        case "exhausted": return L10n.string("purchases.status.usedUp")
        case "redeemed": return L10n.string("purchases.status.redeemed")
        case "cancelled": return L10n.string("purchases.status.cancelled")
        // A pass or membership the viewer bought as a gift that its
        // recipient has not claimed: theirs to hold, not to spend.
        case "awaitingClaim": return L10n.string("purchases.status.awaitingClaim")
        default: return raw.capitalized
        }
    }

    public static func tone(_ raw: String) -> StatusBadge.Tone {
        switch raw {
        case "active": return .positive
        case "pastDue", "unpaid", "incomplete", "paymentActionRequired": return .critical
        default: return .neutral
        }
    }

    /// Whether a buyer's list tags it: never a live purchase, only one that
    /// has ended or needs attention.
    static func isTagged(_ raw: String) -> Bool {
        raw != "active" && raw != "trialing"
    }

    static func isLive(_ raw: String) -> Bool {
        !["expired", "exhausted", "redeemed", "cancelled", "awaitingClaim"].contains(raw)
    }
}
