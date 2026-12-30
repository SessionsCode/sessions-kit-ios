// The buyer apps' shared screens are iPhone-only (UIKit, Stripe, passkeys);
// the package still builds on macOS for its tests, so they compile away there.
#if canImport(UIKit)
import Foundation
import SessionsGraphQL
import SessionsModels
import SessionsVerticals

/// Profile + saved payment methods for the account settings page.
struct AccountSettingsQuery: CachedGraphQLOperation {
    static let operationName = "AccountSettings"
    static let document = """
    query AccountSettings {
      me {
        user { id name { full } email }
        paymentMethods {
          id
          brand
          last4
          expiryMonth
          expiryYear
          isDefault
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Me: Decodable, Sendable {
            struct User: Decodable, Sendable {
                let id: ID
                let name: PersonNameData
                let email: String?
            }
            struct PaymentMethod: Decodable, Sendable {
                let id: ID
                let brand: String?
                let last4: String?
                let expiryMonth: Int?
                let expiryYear: Int?
                let isDefault: Bool
            }
            let user: User
            let paymentMethods: [PaymentMethod]
        }
        let me: Me?
    }

    let variables = Variables()
}

struct CreatePaymentMethodSetupIntentMutation: GraphQLOperation {
    static let operationName = "CreatePaymentMethodSetupIntent"
    static let document = """
    mutation CreatePaymentMethodSetupIntent {
      createPaymentMethodSetupIntent {
        setupIntent { clientSecret }
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct SetupIntent: Decodable, Sendable { let clientSecret: String }
            let setupIntent: SetupIntent?
            let errors: [OperationErrorData]
        }
        let createPaymentMethodSetupIntent: Payload
    }
    let variables = Variables()
}

struct RecordPaymentMethodAttachedMutation: GraphQLOperation {
    static let operationName = "RecordPaymentMethodAttached"
    static let document = """
    mutation RecordPaymentMethodAttached($paymentMethod: ID!) {
      recordPaymentMethodAttached(paymentMethod: $paymentMethod) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let paymentMethod: String }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let recordPaymentMethodAttached: Payload
    }
    let variables: Variables
}

struct SetDefaultPaymentMethodMutation: GraphQLOperation {
    static let operationName = "SetDefaultPaymentMethod"
    static let document = """
    mutation SetDefaultPaymentMethod($paymentMethod: ID!) {
      setDefaultPaymentMethod(paymentMethod: $paymentMethod) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let paymentMethod: String }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let setDefaultPaymentMethod: Payload
    }
    let variables: Variables
}

struct RemovePaymentMethodMutation: GraphQLOperation {
    static let operationName = "RemovePaymentMethod"
    static let document = """
    mutation RemovePaymentMethod($paymentMethod: ID!) {
      removePaymentMethod(paymentMethod: $paymentMethod) {
        errors { field message }
      }
    }
    """
    struct Variables: Encodable, Sendable { let paymentMethod: String }
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable { let errors: [OperationErrorData] }
        let removePaymentMethod: Payload
    }
    let variables: Variables
}

struct DeleteAccountMutation: GraphQLOperation {
    static let operationName = "DeleteAccount"
    static let document = """
    mutation DeleteAccount {
      deleteAccount { ok errors { field message } }
    }
    """
    struct Variables: Encodable, Sendable {}
    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let ok: Bool
            let errors: [OperationErrorData]
        }
        let deleteAccount: Payload
    }
    let variables = Variables()
}
/// Whether the signed-in person has any passkey: an account card offers one
/// while they have none, as the web's `/account` does (Go's Account tab, the
/// white label's Account).
public struct AccountPasskeyStatusQuery: GraphQLOperation {
    public static let operationName = "AccountPasskeyStatus"
    public static let document = """
    query AccountPasskeyStatus {
      me { passkeys { id } }
    }
    """

    public struct Data: Decodable, Sendable {
        public struct Me: Decodable, Sendable {
            public struct Passkey: Decodable, Sendable { public let id: ID }
            public let passkeys: [Passkey]
        }
        public let me: Me?
    }

    public let variables = EmptyVariables()

    public init() {}
}

#endif
