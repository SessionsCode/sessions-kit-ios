import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

/// A gift card the signed-in buyer holds at a business — claimed from a gift
/// email or redeemed by code — that can pay for a checkout there. Checkout
/// settles gift cards by code, so the code is kept to send as
/// `giftCardCode`; a screen only ever shows its last four. The web's
/// `HeldGiftCard` (`packages/ui-compositions/payment/heldGiftCards.ts`).
public struct HeldGiftCard: Sendable, Hashable, Identifiable {
    public let id: ID
    public let code: String
    public let balance: Int
    public let createdAt: String

    public init(id: ID, code: String, balance: Int, createdAt: String) {
        self.id = id
        self.code = code
        self.balance = balance
        self.createdAt = createdAt
    }

    /// "32J4": what a row shows of its code.
    public var last4: String? { GiftCardCodeLabel.last4(code) }

    /// What this card pays of a total, and what it leaves for a card: it
    /// draws up to its balance, the way checkout settles it.
    public func split(total: Int) -> (covered: Int, remainder: Int) {
        let total = max(0, total)
        let covered = min(balance, total)
        return (covered, total - covered)
    }

    /// Its Pay with row's line, the product checkout's: "•••• 32J4 · $50.00
    /// available" while it covers `total`, else "•••• 32J4 · Pays $40.00,
    /// $59.00 by card". Only the last four, never the whole code.
    public func payDetail(total: Int, money: (Int) -> String) -> String {
        let parts = self.split(total: total)
        let tail = self.last4 ?? ""
        if parts.remainder > 0 {
            return L10n.format("checkout.heldGiftCard.split %@ %@ %@", table: .products, tail, money(parts.covered), money(parts.remainder))
        }
        return L10n.format("checkout.heldGiftCard.balance %@ %@", table: .products, tail, money(balance))
    }

    /// The one held gift card a checkout offers — an order takes a single
    /// `giftCardCode`: the oldest that covers the whole total, as the session
    /// checkout picks, else the one with the most left, so the card is
    /// charged as little as it can be.
    public static func preferred(_ cards: [HeldGiftCard], total: Int) -> HeldGiftCard? {
        if let covering = cards.first(where: { $0.balance >= total }) { return covering }
        return cards.max { $0.balance < $1.balance }
    }
}

/// The viewer's live entitlements, for the gift cards among them a checkout
/// can pay with. Filtered to one business on the device: every app reads
/// `Me.entitlements` across businesses (Blueprint's account does the same).
struct HeldGiftCardsQuery: GraphQLOperation {
    static let operationName = "HeldGiftCards"
    static let document = """
    query HeldGiftCards {
      me {
        entitlements {
          id
          kind
          status
          balanceRemaining
          giftCardCode
          createdAt
          owner { business { id name } }
        }
      }
    }
    """

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Entitlement: Decodable, Sendable {
                struct Owner: Decodable, Sendable {
                    struct Business: Decodable, Sendable {
                        let id: ID
                        /// Matches a business only known by name (a balance
                        /// to pay in an app that spans businesses).
                        var name: String? = nil
                    }
                    let business: Business
                }
                let id: ID
                let kind: String
                let status: String
                let balanceRemaining: Int?
                let giftCardCode: String?
                let createdAt: String
                let owner: Owner
            }
            let entitlements: [Entitlement]
        }
        let me: Me?
    }

    let variables = EmptyVariables()

    /// The gift cards held at `business` that can still pay: live, with a
    /// code and a balance left, oldest first.
    static func heldGiftCards(in data: Data, business: ID) -> [HeldGiftCard] {
        heldGiftCards(in: data) { $0.id == business }
    }

    /// The same, for a business only known by name.
    static func heldGiftCards(in data: Data, businessNamed name: String) -> [HeldGiftCard] {
        heldGiftCards(in: data) { $0.name == name }
    }

    private static func heldGiftCards(
        in data: Data,
        where matches: (Data.Me.Entitlement.Owner.Business) -> Bool
    ) -> [HeldGiftCard] {
        (data.me?.entitlements ?? [])
            .filter { matches($0.owner.business) }
            .compactMap { entitlement -> HeldGiftCard? in
                guard entitlement.kind.lowercased() == "giftcard",
                      entitlement.status.lowercased() == "active",
                      let code = entitlement.giftCardCode?.trimmingCharacters(in: .whitespaces), !code.isEmpty,
                      let balance = entitlement.balanceRemaining, balance > 0
                else { return nil }
                return HeldGiftCard(id: entitlement.id, code: code, balance: balance, createdAt: entitlement.createdAt)
            }
            .sorted { ($0.createdAt, $0.id.rawValue) < ($1.createdAt, $1.id.rawValue) }
    }
}

extension VerticalsHost {
    /// The gift cards the signed-in viewer holds at `business` with a balance
    /// left, oldest first. Empty signed out, or when the read fails: the card
    /// stays the way to pay.
    public func heldGiftCards(at business: ID?) async -> [HeldGiftCard] {
        guard isSignedIn, let business else { return [] }
        guard let data = try? await client.run(HeldGiftCardsQuery()) else { return [] }
        return HeldGiftCardsQuery.heldGiftCards(in: data, business: business)
    }
}

extension AccountHost {
    /// The gift cards the signed-in viewer holds at the business a balance
    /// is owed to: by its id where the app is one business's, else by its
    /// name. The settlement preview still checks the code against the
    /// business, so a namesake's card is refused rather than spent.
    func heldGiftCards(named name: String) async -> [HeldGiftCard] {
        guard businessId != nil || !name.isEmpty,
              let data = try? await client.run(HeldGiftCardsQuery()) else { return [] }
        if let businessId { return HeldGiftCardsQuery.heldGiftCards(in: data, business: businessId) }
        return HeldGiftCardsQuery.heldGiftCards(in: data, businessNamed: name)
    }
}
