#if canImport(UIKit)
import Foundation
import SessionsGraphQL
import SessionsModels

/// Lightweight `me` query used on launch to confirm the stored auth token
/// still resolves to a user. Returns a small payload so launch stays fast —
/// richer per-screen data is loaded by each feature on appearance.
public struct MeSummaryQuery: CachedGraphQLOperation {
    public static let operationName = "MeSummary"
    public static let document = """
    query MeSummary {
      me {
        user { id name { full } email avatar { url(width: 168) thumbhash } }
      }
    }
    """

    public struct Variables: Encodable, Sendable { public init() {} }

    public struct Data: Decodable, Sendable {
        public struct Me: Decodable, Sendable {
            public struct User: Decodable, Sendable {
                public let id: ID
                public let name: PersonNameData
                public let email: String?
                public let avatar: Avatar?
                public struct Avatar: Decodable, Sendable { public let url: String?; public let thumbhash: String? }
            }
            public let user: User
        }
        public let me: Me?
    }

    public let variables = Variables()

    public init() {}
}
#endif
