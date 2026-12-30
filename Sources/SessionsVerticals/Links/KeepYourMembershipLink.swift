import Foundation

/// A studio's Keep your membership link, `/@<handle>/keep-your-membership`
/// on the Go host: what the studio's migration emails send a member who is
/// already signed in, and where the web's step lives. Every port reads the
/// same shared cases (`apps/web/server/app-links/keep-your-membership-link-cases.json`);
/// the Android twin is `KeepYourMembershipLink.kt`. The signed-out invite
/// (`/auth/migration-invite/<token>`) signs someone in on the web, so it is
/// not one.
public enum KeepYourMembershipLink {
    static let segment = "keep-your-membership"

    /// The business handle of a Keep your membership link (a trailing slash
    /// and a query allowed), on one of `hosts` when given; nil for any other
    /// URL.
    public static func handle(_ url: URL, hosts: [String]? = nil) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        if let hosts {
            guard let host = url.host?.lowercased(), hosts.contains(where: { $0.lowercased() == host }) else { return nil }
        }
        // `pathComponents` decodes each segment (`caf%C3%A9` → `café`).
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard segments.count == 2,
              segments[0].hasPrefix("@"), segments[0].count > 1,
              segments[1] == segment
        else { return nil }
        return String(segments[0].dropFirst())
    }
}
