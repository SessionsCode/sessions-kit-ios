import Foundation
import SessionsGraphQL
import SessionsModels

/// A studio's id and name from its handle: the Keep your membership reads
/// and mutations take the business's id, and a link carries only its handle.
struct KeepYourMembershipBusinessQuery: GraphQLOperation {
    static let operationName = "KeepYourMembershipBusiness"
    static let document = """
    query KeepYourMembershipBusiness($handle: String!) {
      business(handle: $handle) { id name localization { timezone currency } }
    }
    """

    struct Variables: Encodable, Sendable { let handle: String }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            struct Localization: Decodable, Sendable {
                /// IANA zone: the first charge's day is the studio's.
                let timezone: String?
                /// What the studio charges in: a membership row with no
                /// currency of its own is shown in this one.
                let currency: String?
            }
            let id: ID
            let name: String
            let localization: Localization?
        }
        let business: Business?
    }

    let variables: Variables
}

/// The member's move, as the step draws it — the web's
/// `KeepYourMembershipFields`, repeated per document as the web's are.
public struct KeepYourMembershipData: Decodable, Sendable, Equatable {
    public struct Card: Decodable, Sendable, Equatable {
        public let brand: String?
        public let last4: String?
        public let expMonth: Int?
        public let expYear: Int?
        public let verified: Bool
        public let refused: Bool
    }

    public struct Membership: Decodable, Sendable, Equatable, Identifiable {
        public let id: ID
        public let name: String
        public let firstChargeAt: DateTime?
        /// In cents.
        public let amount: Int?
        public let currency: String?
        public let onSessions: Bool
    }

    public let businessName: String
    /// `mindbody` or `marianatek`.
    public let sourcePlatform: String
    public let card: Card?
    public let memberships: [Membership]

    static let keepYourMembershipFields = """
    businessName
    sourcePlatform
    card { brand last4 expMonth expYear verified refused }
    memberships { id name firstChargeAt amount currency onSessions }
    """
}

struct KeepYourMembershipQuery: GraphQLOperation {
    static let operationName = "KeepYourMembership"
    static let document = """
    query KeepYourMembership($business: ID!) {
      keepYourMembership(business: $business) {
        \(KeepYourMembershipData.keepYourMembershipFields)
      }
    }
    """

    struct Variables: Encodable, Sendable { let business: ID }

    struct Data: Decodable, Sendable {
        let keepYourMembership: KeepYourMembershipData?
    }

    let variables: Variables
}

/// A SetupIntent on the studio's own Stripe account, for a different card.
struct PrepareKeepYourMembershipCardMutation: GraphQLOperation {
    static let operationName = "PrepareKeepYourMembershipCard"
    static let document = """
    mutation PrepareKeepYourMembershipCard($business: ID!) {
      prepareKeepYourMembershipCard(business: $business) {
        clientSecret
        stripeAccountId
        publishableKey
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable { let business: ID }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let clientSecret: String?
            let stripeAccountId: String?
            let publishableKey: String?
            let errors: [OperationErrorData]
        }
        let prepareKeepYourMembershipCard: Payload
    }

    let variables: Variables
}

/// Puts the card the member just confirmed on file at the studio.
struct CompleteKeepYourMembershipCardMutation: GraphQLOperation {
    static let operationName = "CompleteKeepYourMembershipCard"
    static let document = """
    mutation CompleteKeepYourMembershipCard($business: ID!, $setupIntent: ID!) {
      completeKeepYourMembershipCard(business: $business, setupIntent: $setupIntent) {
        keepYourMembership {
          \(KeepYourMembershipData.keepYourMembershipFields)
        }
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let business: ID
        let setupIntent: ID
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let keepYourMembership: KeepYourMembershipData?
            let errors: [OperationErrorData]
        }
        let completeKeepYourMembershipCard: Payload
    }

    let variables: Variables
}
