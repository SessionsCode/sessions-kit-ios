// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import Foundation
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

// MARK: - Checkout input

/// One basket for the commerce `checkout` mutation. Every native flow sends
/// exactly one item; the field exists as a list because one order can carry
/// several.
struct CheckoutInput: Encodable, Sendable {
    let items: [CheckoutItemInput]
    var discountCode: String? = nil
    var giftCardCode: String? = nil
    var formData: [RegistrationDataInput]? = nil
    /// The buyer's yes to a membership's renewals. The server refuses a basket
    /// holding a priced membership without it; nil for anything else.
    var recurringConsentAccepted: Bool? = nil
    /// A signed-out guest, at a business that takes them.
    var buyer: BuyerInput? = nil
}

/// A `@oneOf` input: the server rejects a basket item that names more than one
/// branch, so an unused branch has to be absent rather than null. Swift's
/// synthesized encoding omits nil properties, which is what keeps that true.
struct CheckoutItemInput: Encodable, Sendable {
    var session: SessionItemInput? = nil
    var product: ProductItemInput? = nil
}

/// A claim on one session — the commerce shape of what `registerForActivity`
/// used to take as loose arguments.
struct SessionItemInput: Encodable, Sendable {
    let id: ID
    var participant: ParticipantSelectionInput? = nil
    /// A pass or membership to settle the line with instead of money — the
    /// successor to `registerForActivity`'s `productPurchase`.
    var useEntitlement: ID? = nil
}

struct ProductItemInput: Encodable, Sendable {
    let id: ID
    var quantity: Int? = nil
}

/// Also `@oneOf`. `self` is a Swift keyword, so the property is renamed and
/// mapped back to the wire name.
struct ParticipantSelectionInput: Encodable, Sendable {
    var isSelf: Bool? = nil
    var familyMember: ID? = nil
    var guest: GuestRegistrationInput? = nil

    private enum CodingKeys: String, CodingKey {
        case isSelf = "self"
        case familyMember
        case guest
    }
}

/// Identifies a guest the signed-in viewer is booking on behalf of. The server
/// derives a placeholder name from the email prefix when `name` is nil.
struct GuestRegistrationInput: Encodable, Sendable, Hashable {
    let email: String
    let name: String?
}

/// Shape of a single entry in the `formData` array submitted with a checkout.
/// Keys follow the reverse-DNS convention the web client uses (e.g.
/// `website.sessions.registration.notes`).
struct RegistrationDataInput: Encodable, Sendable, Hashable {
    let key: String
    let value: String
}

// MARK: - Checkout output

/// A Stripe checkout handle returned by `checkout` when money is owed: present
/// Stripe with `clientSecret`, then fulfil the order with `completePurchase`.
///
/// `paymentId` is kept because the payment sheet's own telemetry reports it;
/// the mutation that fulfils the order is keyed on the *purchase*, which is why
/// `CheckoutResultData` hands both back together.
struct CheckoutSessionData: Decodable, Sendable {
    let clientSecret: String
    let paymentId: ID
    /// The connected account the intent was minted on — a direct charge, so
    /// PaymentSheet has to confirm on this account. Read from the minted
    /// intent rather than from the page, where a never-charged test-mode
    /// business has no account yet. Null only for a platform intent.
    let stripeAccountId: String?
}

/// The order a checkout minted, with the places it booked.
public struct PurchaseData: Decodable, Sendable, Equatable {
    public struct BookingData: Decodable, Sendable, Equatable {
        public let id: ID
        public let status: String
        public let waitlistPosition: Int?
    }

    public let id: ID
    public let status: String
    public let bookings: [BookingData]
}

/// A `CheckoutResult`. A free or fully credit-funded basket comes back with a
/// completed `purchase` and no `checkoutSession`; anything owing carries both.
public struct CheckoutResultData: Decodable, Sendable {
    let purchase: PurchaseData?
    let checkoutSession: CheckoutSessionData?
    let errors: [OperationErrorData]
}

// MARK: - Operations

/// Fulfils an order after Stripe confirms the payment: mints the bookings and
/// entitlements the basket bought.
///
/// The name is frozen at `CompleteCheckout` for the same budget reason as the
/// product mint (`PurchaseProduct`, now in `SessionsVerticals`), and because this runs *after* the charge — the half of the
/// pair where losing the raise costs the buyer their confirmation.
struct CompleteCheckoutMutation: GraphQLOperation {
    static let operationName = "CompleteCheckout"
    static let document = """
    mutation CompleteCheckout($purchase: ID!) {
      completePurchase(purchase: $purchase) {
        purchase {
          id
          status
          bookings { id status waitlistPosition }
        }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let purchase: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let purchase: PurchaseData?
            let errors: [OperationErrorData]
        }
        let completePurchase: Payload
    }

    let variables: Variables
}
#endif
