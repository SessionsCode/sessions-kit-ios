import Foundation

/// The schema's `JSONPath` scalar — what `OperationError.field` carries — as
/// its segments, without the `$` root: `"$.formData[0].value"` reads as
/// `["formData", "0", "value"]`, a bare `"smsPhone"` as `["smsPhone"]`, and `"$"`
/// as `[]`. The server sends a string; an array of segments is accepted too.
public enum JSONPath {
    public static func segments(_ path: String) -> [String] {
        String(path.drop(while: { $0 == "$" }))
            .split(whereSeparator: { $0 == "." || $0 == "[" || $0 == "]" })
            .map(String.init)
    }
}

public extension KeyedDecodingContainer {
    /// Reads a `JSONPath` as its segments; `nil` when absent or null.
    func decodeJSONPathIfPresent(forKey key: Key) throws -> [String]? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let path = try? decode(String.self, forKey: key) {
            return JSONPath.segments(path)
        }
        return try decode([String].self, forKey: key)
    }
}
