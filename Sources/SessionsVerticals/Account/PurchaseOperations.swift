import Foundation
import SessionsGraphQL
import SessionsModels

// Documents for the receipt on a purchase's detail page and for paying what
// an order still owes, read from the web's `AccountPurchaseDetailsPage`,
// `AccountPurchasesPage` (its order history) and `PayCollectionPage`.

/// One order as its receipt shows it: what was bought, what it came to, how
/// it was paid and what is still owed.
struct ReceiptOrderData: Decodable, Sendable, Hashable {
    struct Item: Decodable, Sendable, Hashable {
        let id: ID
        let name: String
        let quantity: Int
        /// The price it sold at, whose step says when it sold in sets.
        let price: Price?
        struct Price: Decodable, Sendable, Hashable { let quantityStep: Int? }
        let discountAmount: Int
        let taxAmount: Int
        let totalAmount: Int
    }
    struct Funding: Decodable, Sendable, Hashable {
        struct Payment: Decodable, Sendable, Hashable {
            struct Card: Decodable, Sendable, Hashable {
                let brand: String?
                let last4: String?
            }
            let id: ID
            let card: Card?
        }
        struct GiftCard: Decodable, Sendable, Hashable {
            let id: ID
            let giftCardCode: String?
        }
        let id: ID
        let source: String
        let amount: Int
        let createdAt: DateTime
        let payment: Payment?
        let giftCard: GiftCard?
    }
    let id: ID
    let confirmationCode: String
    let currency: String
    let subtotal: Int
    let discountTotal: Int
    let taxTotal: Int
    let tipTotal: Int
    /// Optional so an older server's answer still decodes.
    let donationTotal: Int?
    let total: Int
    let balanceDue: Int
    let placedAt: DateTime
    let items: [Item]
    let fundings: [Funding]
}

/// The order behind one wallet entitlement, and the key its business charges
/// a balance with.
struct EntitlementReceiptQuery: CachedGraphQLOperation {
    static let operationName = "NativeEntitlementReceipt"
    static let document = """
    query NativeEntitlementReceipt {
      me {
        entitlements(includeInactive: true) {
          id
          product {
            __typename
            ... on Pass { stripePublishableKey }
            ... on Membership { stripePublishableKey }
            ... on GiftCard { stripePublishableKey }
            ... on PhysicalProduct { stripePublishableKey }
          }
          purchaseItem {
            id
            purchase { ...ReceiptOrder }
          }
        }
      }
    }

    fragment ReceiptOrder on Purchase {
      id
      confirmationCode
      currency
      subtotal
      discountTotal
      taxTotal
      tipTotal
      donationTotal
      total
      balanceDue
      placedAt
      items { id name quantity price { quantityStep } discountAmount taxAmount totalAmount }
      fundings {
        id
        source
        amount
        createdAt
        payment { id card { brand last4 } }
        giftCard { id giftCardCode }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Entitlement: Decodable, Sendable {
                struct Product: Decodable, Sendable {
                    let stripePublishableKey: String?
                }
                struct PurchaseItem: Decodable, Sendable {
                    let id: ID
                    let purchase: ReceiptOrderData
                }
                let id: ID
                let product: Product?
                let purchaseItem: PurchaseItem?
            }
            let entitlements: [Entitlement]
        }
        let me: Me?
    }
    let variables = Variables()
}

/// The viewer's orders, newest first, for the "balance due" list above the
/// Purchases screen's wallet: each one's name, date and what it still owes.
/// Business-scoped on white label.
struct OutstandingOrdersQuery: GraphQLOperation {
    static let operationName = "NativeOutstandingOrders"
    static let document = """
    query NativeOutstandingOrders($business: EntityRef) {
      me {
        orders(first: 50, business: $business) {
          nodes {
            id
            balanceDue
            currency
            placedAt
            items { id name }
          }
        }
      }
    }
    """
    struct Variables: Encodable, Sendable { let business: EntityRef? }
    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct Order: Decodable, Sendable {
                struct Item: Decodable, Sendable {
                    let id: ID
                    let name: String
                }
                let id: ID
                let balanceDue: Int
                let currency: String
                let placedAt: DateTime
                let items: [Item]
            }
            let orders: GraphQLConnection<Order>
        }
        let me: Me?
    }
    let variables: Variables
}

/// What the pay page reads before it charges: the amount, the reason and the
/// business-mode key to confirm with.
struct PurchaseBalanceCollectionQuery: GraphQLOperation {
    static let operationName = "NativePurchaseBalanceCollection"
    static let document = """
    query NativePurchaseBalanceCollection($purchase: ID!) {
      purchaseBalanceCollection(purchase: $purchase) {
        id
        kind
        businessName
        activityName
        amountCents
        currency
        status
        stripePublishableKey
        sessionStartAt
        businessSellsGiftCards
      }
    }
    """
    struct Variables: Encodable, Sendable { let purchase: ID }
    struct Data: Decodable, Sendable {
        struct Collection: Decodable, Sendable {
            let id: ID
            let kind: String
            let businessName: String
            let activityName: String?
            let amountCents: Int
            let currency: String
            let status: String
            let stripePublishableKey: String?
            let sessionStartAt: DateTime?
            /// Whether the business has gift cards to redeem against it — what
            /// decides whether paying offers a gift-card code at all.
            var businessSellsGiftCards: Bool = false

            init(
                id: ID, kind: String, businessName: String, activityName: String?, amountCents: Int,
                currency: String, status: String, stripePublishableKey: String?, sessionStartAt: DateTime?,
                businessSellsGiftCards: Bool = false
            ) {
                self.id = id
                self.kind = kind
                self.businessName = businessName
                self.activityName = activityName
                self.amountCents = amountCents
                self.currency = currency
                self.status = status
                self.stripePublishableKey = stripePublishableKey
                self.sessionStartAt = sessionStartAt
                self.businessSellsGiftCards = businessSellsGiftCards
            }
        }
        let purchaseBalanceCollection: Collection?
    }
    let variables: Variables
}

/// Prices settling a balance against a gift card without touching anything —
/// the web pay page's `PurchaseBalanceSettlementPreview`. Read-only: nothing is
/// debited and no intent is minted, so a wrong code costs nothing.
struct PurchaseBalanceSettlementPreviewQuery: GraphQLOperation {
    static let operationName = "NativePurchaseBalanceSettlementPreview"
    static let document = """
    query NativePurchaseBalanceSettlementPreview($purchase: ID!, $giftCardCode: String) {
      purchaseBalanceSettlementPreview(purchase: $purchase, giftCardCode: $giftCardCode) {
        balanceCents
        currency
        giftCardCode
        giftCardCreditCents
        amountDueCents
        coversFullBalance
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let purchase: ID
        let giftCardCode: String?
    }
    struct Data: Decodable, Sendable {
        struct Preview: Decodable, Sendable, Equatable {
            let balanceCents: Int
            let currency: String
            let giftCardCode: String?
            let giftCardCreditCents: Int
            let amountDueCents: Int
            let coversFullBalance: Bool
            let errors: [OperationErrorData]
        }
        let purchaseBalanceSettlementPreview: Preview?
    }
    let variables: Variables
}

struct CollectPurchaseBalanceMutation: GraphQLOperation {
    static let operationName = "NativeCollectPurchaseBalance"
    static let document = """
    mutation NativeCollectPurchaseBalance($purchase: ID!, $giftCardCode: String) {
      collectPurchaseBalance(purchase: $purchase, giftCardCode: $giftCardCode) {
        checkoutSession { clientSecret stripeAccountId paymentId amount }
        purchase { id balanceDue }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {
        let purchase: ID
        let giftCardCode: String?
    }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Session: Decodable, Sendable {
                let clientSecret: String
                let stripeAccountId: String?
                let paymentId: ID?
                let amount: Int?
            }
            struct Purchase: Decodable, Sendable {
                let id: ID
                let balanceDue: Int
            }
            let checkoutSession: Session?
            let purchase: Purchase?
            let errors: [OperationErrorData]
        }
        let collectPurchaseBalance: Payload
    }
    let variables: Variables
}

struct CompletePurchaseBalanceMutation: GraphQLOperation {
    static let operationName = "NativeCompletePurchaseBalance"
    static let document = """
    mutation NativeCompletePurchaseBalance($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase { id balanceDue }
        refusal
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let purchase: ID }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct Purchase: Decodable, Sendable {
                let id: ID
                let balanceDue: Int
            }
            let purchase: Purchase?
            /// `paymentNotSucceeded`, `fulfillmentRefused`, or null — and null
            /// with `errors` means Stripe could not be read: "may have paid".
            let refusal: String?
            let errors: [OperationErrorData]
        }
        let completePurchase: Payload
    }
    let variables: Variables
}
