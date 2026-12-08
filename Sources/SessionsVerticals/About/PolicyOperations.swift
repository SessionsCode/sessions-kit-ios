import Foundation
import SessionsGraphQL
import SessionsModels

// A business's hosted policy pages (the web's `BusinessPublicPolicyPage`).

/// One `BusinessPolicyBlock`. A home page selects only what its footer's
/// links need (`policies { blocks { id builtInKind customLabel slug mode
/// visible url } }`); the policy page adds the document itself.
public struct BusinessPolicyBlock: Decodable, Sendable, Hashable {
    public let id: ID
    /// `BusinessPolicyKind`: privacy, terms, cancellationRefund,
    /// californiaPrivacy, consumerHealthData — or null for a custom block.
    public let builtInKind: String?
    public let customLabel: String?
    public let slug: String
    /// `BusinessPolicyMode`: default, externalUrl or hostedContent.
    public let mode: String
    public let visible: Bool
    public let url: String?
    var contentMarkdown: String? = nil
    var contentUpdatedAt: DateTime? = nil

    public init(id: ID, builtInKind: String?, customLabel: String?, slug: String, mode: String, visible: Bool, url: String?) {
        self.id = id
        self.builtInKind = builtInKind
        self.customLabel = customLabel
        self.slug = slug
        self.mode = mode
        self.visible = visible
        self.url = url
    }
}

struct BusinessPolicyQuery: CachedGraphQLOperation {
    static let operationName = "BusinessPolicy"
    static let document = """
    query BusinessPolicy($handle: String!) {
      business(handle: $handle) {
        id
        name
        policies {
          blocks {
            id
            builtInKind
            customLabel
            slug
            mode
            visible
            url
            contentMarkdown
            contentUpdatedAt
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
            struct Policies: Decodable, Sendable {
                let blocks: [BusinessPolicyBlock]
            }

            let id: ID
            let name: String
            let policies: Policies
        }

        let business: Business?
    }

    let variables: Variables
}
