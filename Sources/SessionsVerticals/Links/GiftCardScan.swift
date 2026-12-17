import Foundation

/// A gift card's own link and what a scan of its QR code puts in a gift card
/// code field. The link is `/@<handle>/redeem/gift-card/<CODE>` on the Go
/// host, beside a redemption offer's `/@<handle>/redeem/offer/<CODE>`: what
/// the QR code on a gift card (its email, the buyer's purchase) encodes.
/// Every port reads the same shared cases (`gift-card-scan-cases.json`); the
/// TypeScript original is `packages/core/gift-card-link.ts` and the Android
/// twin `GiftCardScan.kt`.
public enum GiftCardScan {
    /// What a scan came to: the code, and the business whose link it was
    /// (nil for a bare code).
    public struct Result: Equatable, Sendable {
        public let code: String
        public let business: String?
    }

    /// A gift card link's business handle and code (nil when the link has
    /// none, or one that isn't a code).
    public struct Link: Equatable, Sendable {
        public let business: String
        public let code: String?
    }

    /// The redeem links' segments: `/@handle/redeem/gift-card/<code>`.
    public static let redeemSegment = "redeem"
    public static let giftCardSegment = "gift-card"
    /// The longest code a field takes from a link or a scan.
    static let maxCodeLength = 40

    /// A code as a person or a scan might hand it over (`" tl3f-73jh "`), in
    /// the shape a field shows (`"TL3F-73JH"`), or nil when it isn't one:
    /// letters and digits in dash-separated groups, 3 to 40 characters.
    public static func normalize(_ text: String) -> String? {
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (3...maxCodeLength).contains(code.count) else { return nil }
        let groups = code.split(separator: "-", omittingEmptySubsequences: false)
        let isCode = groups.allSatisfy { group in
            !group.isEmpty && group.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
        }
        return isCode ? code : nil
    }

    /// What scanned (or pasted) `text` puts in a gift card code field: the
    /// code from a gift card link on any http(s) host, or a bare code. Nil
    /// for anything else, which the field refuses as not a gift card.
    public static func code(from text: String) -> Result? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("https://") || lowered.hasPrefix("http://") {
            guard let url = URL(string: trimmed),
                  let link = link(url),
                  let code = link.code
            else { return nil }
            return Result(code: code, business: link.business)
        }
        return normalize(trimmed).map { Result(code: $0, business: nil) }
    }

    /// The link for `code` at the business `handle` on `origin` (the Go
    /// host's): what a gift card's QR code encodes.
    public static func redeemURL(origin: URL, handle: String, code: String) -> URL? {
        guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else { return nil }
        let normalized = normalize(code) ?? code
        components.path = "/@\(handle)/\(redeemSegment)/\(giftCardSegment)/\(normalized)"
        components.query = nil
        return components.url
    }

    /// The business and code of a gift card link
    /// (`/@handle/redeem/gift-card/<code>`, a trailing slash allowed) on any
    /// http(s) host, or on one of `hosts` when given; nil for any other URL.
    public static func link(_ url: URL, hosts: [String]? = nil) -> Link? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        if let hosts {
            guard let host = url.host?.lowercased(), hosts.contains(where: { $0.lowercased() == host }) else { return nil }
        }
        // `pathComponents` decodes each segment (`caf%C3%A9` → `café`).
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard (3...4).contains(segments.count),
              segments[0].hasPrefix("@"), segments[0].count > 1,
              segments[1] == redeemSegment, segments[2] == giftCardSegment
        else { return nil }
        let code = segments.count == 4 ? normalize(segments[3]) : nil
        return Link(business: String(segments[0].dropFirst()), code: code)
    }
}
