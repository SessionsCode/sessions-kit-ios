import Foundation
import SessionsGraphQL
import SessionsModels

/// `ProductItemInput`: one product line, bought for the buyer or as a gift.
struct ProductItemInput: Encodable, Sendable {
    let id: ID
    var gift: ProductPurchaseGiftInput? = nil
    /// The buyer's name for the alias boards of the challenges it signs them
    /// up for. Never on a gift.
    var leaderboardAlias: String? = nil
}

/// `ProductPurchaseGiftInput`: who a gifted product goes to, and when. The web
/// sends the same fields (`#giftInput` in `PublicPurchaseModel.ts`); a gift
/// sent now omits `scheduledSendAt`, and a scheduled one sends an ISO 8601
/// instant with its zone, which the server refuses before charging otherwise.
struct ProductPurchaseGiftInput: Encodable, Sendable, Equatable {
    let recipientName: String
    let recipientEmail: String
    var message: String? = nil
    var scheduledSendAt: String? = nil
}

/// Buys a catalog product — pass, membership, gift card or physical item.
///
/// The operation *name* stays `PurchaseProduct`, the native apps' frozen name
/// for this mint: the raised checkout budget is keyed on the name a client
/// sends (the server's `CHECKOUT_OPERATION_NAMES`),
/// and losing it would abort a purchase after the card was charged.
struct ProductCheckoutMutation: GraphQLOperation {
    static let operationName = "PurchaseProduct"
    static let document = """
    mutation PurchaseProduct(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $discountCode: String
      $giftCardCode: String
      $formData: [RegistrationDataInput!]
      $recurringConsentAccepted: Boolean
      $taxCalculationId: ID
      $attribution: AttributionInput
    ) {
      checkout(
        items: $items
        buyer: $buyer
        discountCode: $discountCode
        giftCardCode: $giftCardCode
        formData: $formData
        recurringConsentAccepted: $recurringConsentAccepted
        taxCalculationId: $taxCalculationId
        attribution: $attribution
      ) {
        purchase { id status confirmationCode }
        checkoutSession { clientSecret stripeAccountId }
        errors { field message }
      }
    }
    """

    typealias Variables = CheckoutInput

    struct Payload: CheckoutPayload {
        struct Purchase: Decodable, Sendable {
            let id: ID
            /// What the bought view's quiet line shows. Optional so an
            /// answer without it still decodes.
            let confirmationCode: String?
        }
        struct Session: Decodable, Sendable {
            let clientSecret: String
            let stripeAccountId: String?
        }
        let purchase: Purchase?
        let checkoutSession: Session?
        let errors: [OperationErrorData]

        var purchaseId: ID? { purchase?.id }
        var clientSecret: String? { checkoutSession?.clientSecret }
        var stripeAccountId: String? { checkoutSession?.stripeAccountId }
    }

    struct Data: Decodable, Sendable {
        let checkout: Payload
    }

    let variables: Variables
}

/// Prices a product basket without minting anything — the web's
/// `PreviewProductCheckout`, taking the same input `checkout` does, so the
/// summary the buyer reads and the amount they are charged are worked out by
/// one function on the server. A code the server doesn't recognise comes back
/// with no matching `applied` credit (and a field error), which is how the
/// sheet rejects it before Stripe ever opens.
struct PreviewProductCheckoutQuery: GraphQLOperation {
    static let operationName = "PreviewProductCheckout"
    static let document = """
    query PreviewProductCheckout(
      $items: [CheckoutItemInput!]!
      $buyer: BuyerInput
      $discountCode: String
      $giftCardCode: String
    ) {
      previewCheckout(
        items: $items
        buyer: $buyer
        discountCode: $discountCode
        giftCardCode: $giftCardCode
      ) {
        currency
        subtotal
        discountTotal
        taxTotal
        taxBreakdown { jurisdiction amount }
        total
        taxCalculationId
        applied { kind amount }
        errors { field message }
      }
    }
    """

    typealias Variables = CheckoutInput

    struct Data: Decodable, Sendable {
        struct Preview: Decodable, Sendable {
            struct Applied: Decodable, Sendable {
                let kind: String
                let amount: Int
            }
            let currency: String?
            let subtotal: Int
            let discountTotal: Int
            let taxTotal: Int
            let taxBreakdown: [CheckoutTaxLine]?
            let total: Int
            let taxCalculationId: String?
            let applied: [Applied]
            let errors: [OperationErrorData]
        }
        let previewCheckout: Preview
    }

    let variables: Variables
}

/// What the buyer will pay, from `previewCheckout`.
public struct ProductCheckoutPreview: Sendable, Hashable {
    public let subtotal: Int
    public let discount: Int
    public let tax: Int
    public let taxLines: [CheckoutTaxLine]
    public let total: Int
    /// The applied gift card's credit, taken off the total.
    public let giftCard: Int
    /// What the card is charged: the total less the gift card.
    public var amountDue: Int { max(0, total - giftCard) }
    let taxCalculationId: String?
    let discountApplied: Bool
}

extension PreviewProductCheckoutQuery.Data.Preview {
    var snapshot: ProductCheckoutPreview {
        let credit = { (kind: String) in applied.first { $0.kind == kind }?.amount ?? 0 }
        return ProductCheckoutPreview(
            subtotal: subtotal,
            discount: discountTotal,
            tax: taxTotal,
            taxLines: taxBreakdown ?? [],
            total: total,
            giftCard: credit("giftCard"),
            taxCalculationId: taxCalculationId,
            discountApplied: credit("discountCode") > 0 || discountTotal > 0
        )
    }

    /// The message the server wrote for a field, under either spelling of it.
    func message(for field: String) -> String? {
        errors.first { $0.field?.last == field }?.message
    }
}
