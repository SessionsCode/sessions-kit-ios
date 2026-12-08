#if canImport(UIKit)
import Foundation
import SessionsGraphQL

/// Decodable mirror of the GraphQL `OperationError { field: JSONPath, message }`
/// returned by mutation payloads. `field` is the path's segments when present;
/// consumers usually only surface `message`.
struct OperationErrorData: Decodable, Sendable, Hashable {
    let field: [String]?
    let message: String
}

extension OperationErrorData {
    private enum CodingKeys: String, CodingKey { case field, message }

    /// `field` is the schema's `JSONPath` string, read as its segments.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            field: try container.decodeJSONPathIfPresent(forKey: .field),
            message: try container.decode(String.self, forKey: .message))
    }
}

extension Array where Element == OperationErrorData {
    /// Joined, user-presentable summary of the errors, or `nil` when empty.
    var combinedMessage: String? {
        guard !isEmpty else { return nil }
        return map(\.message).joined(separator: "\n")
    }
}

extension String {
    /// Trimmed value, or `nil` when empty/whitespace — handy for optional
    /// GraphQL string arguments like discount/gift-card codes.
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
#endif
