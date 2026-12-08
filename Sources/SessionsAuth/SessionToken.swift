import Foundation

/// Reads the claims the apps need off their otherwise-opaque session token.
/// Unverified, which is fine: they only decide when to renew and whose the
/// token is, and the server still decides whether a token is good.
public enum SessionToken {
    /// When `token` stops being accepted — its JWT `exp`. `nil` when it
    /// isn't a JWT with an `exp`.
    public static func expiresAt(_ token: String) -> Date? {
        guard let exp = (claims(token)?["exp"] as? NSNumber)?.doubleValue else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    /// Who `token` is for — its JWT `sub`. `nil` when it isn't a JWT with one.
    public static func subject(_ token: String) -> String? {
        guard let sub = claims(token)?["sub"] as? String, !sub.isEmpty else { return nil }
        return sub
    }

    private static func claims(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var base64 = parts[1]
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
