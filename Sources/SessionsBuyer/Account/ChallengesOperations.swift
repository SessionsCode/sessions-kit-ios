#if canImport(UIKit)
import Foundation
import SessionsGraphQL
import SessionsModels

/// Lists a business's challenges and, when signed in, the viewer's own
/// challenge registrations so the model can merge per-challenge progress.
struct BusinessChallengesQuery: GraphQLOperation {
    static let operationName = "BusinessChallenges"
    static let document = """
    query BusinessChallenges($handle: String!) {
      business(handle: $handle) {
        id
        challenges(first: 50) {
          nodes {
            id
            name
            description
            startAt
            endAt
            sessionCount
            active
            registrationCount
          }
        }
      }
      me {
        challengeRegistrations(first: 100) {
          nodes {
            id
            challenge { id }
            progress {
              completedSessionCount
              remainingSessionCount
              percentComplete
              completed
            }
          }
        }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let handle: String
    }

    struct Data: Decodable, Sendable {
        struct Business: Decodable, Sendable {
            let id: ID
            let challenges: GraphQLConnection<ChallengeNode>
        }
        struct Me: Decodable, Sendable {
            let challengeRegistrations: GraphQLConnection<RegistrationNode>
        }
        struct RegistrationNode: Decodable, Sendable {
            struct ChallengeRef: Decodable, Sendable {
                let id: ID
            }
            let id: ID
            let challenge: ChallengeRef
            let progress: ChallengeProgressData
        }
        let business: Business?
        let me: Me?
    }

    let variables: Variables
}

/// Shared decodable for a `Challenge` node.
struct ChallengeNode: Decodable, Sendable {
    let id: ID
    let name: String
    let description: String?
    let startAt: DateTime
    let endAt: DateTime
    let sessionCount: Int
    let active: Bool
    let registrationCount: Int
}

/// Shared decodable for `ChallengeProgress`.
struct ChallengeProgressData: Decodable, Sendable {
    let completedSessionCount: Int
    let remainingSessionCount: Int
    let percentComplete: Double
    let completed: Bool
}
#endif
