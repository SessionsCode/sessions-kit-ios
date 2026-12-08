import Foundation

public protocol GraphQLOperation: Sendable {
    associatedtype Variables: Encodable & Sendable
    associatedtype Data: Decodable & Sendable

    static var operationName: String { get }
    static var document: String { get }

    var variables: Variables { get }
}

public struct EmptyVariables: Encodable, Sendable {
    public init() {}
}

/// Decodes a Relay-style connection's `nodes` list. Most callers only need
/// the flattened nodes, so query `connection { nodes { … } }` and read
/// `connection.nodes`.
public struct GraphQLConnection<Node: Decodable & Sendable>: Decodable, Sendable {
    public let nodes: [Node]
}

/// Cursor info for paginated connections.
public struct GraphQLPageInfo: Decodable, Sendable, Hashable {
    public let endCursor: String?
    public let hasNextPage: Bool

    public init(endCursor: String?, hasNextPage: Bool) {
        self.endCursor = endCursor
        self.hasNextPage = hasNextPage
    }
}

/// A connection that also exposes `pageInfo` for infinite scroll. Query
/// `connection { nodes { … } pageInfo { endCursor hasNextPage } }`.
public struct GraphQLPageConnection<Node: Decodable & Sendable>: Decodable, Sendable {
    public let nodes: [Node]
    public let pageInfo: GraphQLPageInfo
}
