import Foundation
import SessionsGraphQL

/// Joins a business's email list from the home page's lead-capture block —
/// the web `SubscribeToMarketingEmails` mutation. Lives here rather than in
/// `SessionsHomeBlocks` because the mutation is public-schema only, and this
/// module's documents are the ones sent to the public endpoint.
public enum MarketingEmailSubscription {
    public enum Outcome: Sendable, Equatable {
        case subscribed
        /// The server's message, or nil when it gave none (show a generic one).
        case failed(String?)
    }

    public static func subscribe(
        client: GraphQLClient,
        email: String,
        name: String?,
        botChallengeToken: String?
    ) async -> Outcome {
        do {
            let result = try await client.run(SubscribeToMarketingEmailsMutation(variables: .init(
                email: email,
                name: name,
                botChallengeToken: botChallengeToken
            )))
            let payload = result.subscribeToMarketingEmails
            if let message = payload.errors.combinedMessage { return .failed(message) }
            return payload.subscribed ? .subscribed : .failed(nil)
        } catch {
            return .failed(nil)
        }
    }
}

struct SubscribeToMarketingEmailsMutation: GraphQLOperation {
    static let operationName = "SubscribeToMarketingEmails"
    static let document = """
    mutation SubscribeToMarketingEmails($email: String!, $name: String, $botChallengeToken: String) {
      subscribeToMarketingEmails(email: $email, name: $name, botChallengeToken: $botChallengeToken) {
        subscribed
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let email: String
        let name: String?
        let botChallengeToken: String?
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let subscribed: Bool
            let errors: [OperationErrorData]
        }
        let subscribeToMarketingEmails: Payload
    }

    let variables: Variables
}
