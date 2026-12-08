import Foundation

/// An account page on the Sessions Go host that Sessions Go has a screen
/// for: the account home, what's booked, purchases, account settings,
/// reviews and alerts, and a business's own account, schedule and purchases
/// (`/@handle/account…`). These are the shapes Go's `applinks:` entitlement
/// claims in the generated `apple-app-site-association`
/// (the server's `ACCOUNT_LINK_COMPONENTS`), and every port reads the same
/// shared account-link cases. Every other account
/// page stays on the web. The Android twin is `AccountLink.kt` in
/// `android-buyer`.
public enum AccountLink: String, Hashable, Sendable, CaseIterable {
    /// `/account`: the account tab.
    case home
    /// `/account/schedule`: My Sessions.
    case schedule
    /// `/account/purchases`: passes and purchases.
    case purchases
    /// `/account/settings`: account settings (payment methods, profile).
    case settings
    /// `/account/reviews`: the person's reviews.
    case reviews
    /// `/account/alerts`: the person's alerts.
    case alerts

    /// The account screen `url` opens, when it's one on one of `hosts`.
    public static func parse(_ url: URL, hosts: [String]) -> AccountLink? {
        target(url, hosts: hosts)?.page
    }

    /// The business whose own account `url` is (`/@handle/account…`), when
    /// it is one Go opens: that business's account, not the Sessions-wide one.
    public static func businessHandle(_ url: URL, hosts: [String]) -> String? {
        target(url, hosts: hosts)?.business
    }

    private static func target(_ url: URL, hosts: [String]) -> (page: AccountLink, business: String?)? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(),
              hosts.contains(where: { $0.lowercased() == host })
        else { return nil }
        var segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        // A business's own account (`/@handle/account…`, what its emails and
        // site link to): the same screens, for its home, schedule and
        // purchases. Its leagues stay on the web.
        var business: String?
        if let first = segments.first, first.hasPrefix("@"), first.count > 1 {
            business = String(first.dropFirst())
            segments.removeFirst()
        }
        guard segments.first == "account" else { return nil }
        switch segments.count {
        case 1:
            return (.home, business)
        case 2:
            guard let link = AccountLink(rawValue: segments[1]), link != .home else { return nil }
            if business != nil, !Self.businessScoped.contains(link) { return nil }
            return (link, business)
        default:
            return nil
        }
    }

    /// The pages a business's own account has (`/@handle/account/<page>`).
    static let businessScoped: Set<AccountLink> = [.home, .schedule, .purchases]
}
