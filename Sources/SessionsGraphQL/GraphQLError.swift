import Foundation

public struct GraphQLError: Decodable, Hashable, Sendable {
    public let message: String
    public let path: [PathSegment]?
    public let extensions: [String: ExtensionValue]?

    public enum PathSegment: Decodable, Hashable, Sendable {
        case field(String)
        case index(Int)

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                self = .field(string)
            } else if let int = try? container.decode(Int.self) {
                self = .index(int)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Path segment must be String or Int"
                )
            }
        }
    }

    public enum ExtensionValue: Decodable, Hashable, Sendable {
        case string(String)
        case int(Int)
        case bool(Bool)
        case null

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
            } else if let bool = try? container.decode(Bool.self) {
                self = .bool(bool)
            } else if let int = try? container.decode(Int.self) {
                self = .int(int)
            } else if let string = try? container.decode(String.self) {
                self = .string(string)
            } else {
                self = .null
            }
        }
    }
}

public enum GraphQLClientError: Error, Sendable {
    case transport(URLError)
    case httpStatus(Int, Data)
    case graphQLErrors([GraphQLError])
    case decoding(String)
    case encoding(String)
    case unauthorized
    case missingData
}

public extension Error {
    /// A cancelled request rather than a failure. SwiftUI cancels a view's
    /// `.task` when the view leaves the hierarchy (a tab or carousel change),
    /// and the in-flight request then throws `URLError.cancelled`, which the
    /// client wraps as `GraphQLClientError.transport`; structured concurrency
    /// throws `CancellationError`. A load that catches one of these goes back
    /// to `.idle` so it runs again when the view returns, never `.failed`.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let urlError = self as? URLError { return urlError.code == .cancelled }
        if let clientError = self as? GraphQLClientError,
           case .transport(let urlError) = clientError {
            return urlError.code == .cancelled
        }
        return false
    }
}
