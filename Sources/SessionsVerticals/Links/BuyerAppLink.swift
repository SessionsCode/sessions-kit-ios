import Foundation

/// A link to the Sessions Go host that a buyer app (Go, white label) opens on
/// a native screen: a team invite, a family invite or a date poll. These are the shapes
/// the apps' `applinks:` entitlement claims in the generated
/// `apple-app-site-association`, and every port reads the same shared
/// buyer-link cases. A claimed link that
/// parses to nil is one the pattern reached but no screen can read, and the
/// app opens it in a browser instead. The Android twin is `data/BuyerAppLink.kt`
/// in Blueprint.
public enum BuyerAppLink: Hashable, Sendable {
    /// `/teams/invite/<token>` or `/@handle/teams/invite/<token>`.
    case teamInvite(token: String)
    /// `/account/family/accept?invite=<token>`.
    case familyInvite(token: String)
    /// `/apps/polls/<token>`: a date poll's page.
    case groupPoll(token: String)

    /// The native screen `url` opens, when it's a link on one of `hosts`.
    public static func parse(_ url: URL, hosts: [String]) -> BuyerAppLink? {
        if let token = TeamInviteLink.token(from: url, hosts: hosts) {
            return .teamInvite(token: token)
        }
        if let token = FamilyInviteLink.token(from: url, hosts: hosts) {
            return .familyInvite(token: token)
        }
        if let token = GroupPollLink.token(from: url, hosts: hosts) {
            return .groupPoll(token: token)
        }
        return nil
    }
}

/// Reads a family invite out of the accept page's link,
/// `/account/family/accept?invite=<token>`: where the co-guardian invite
/// email's sign-in link lands, and what a forwarded copy of it points at.
public enum FamilyInviteLink {
    static let path = "/account/family/accept"

    /// The invite token, when `url` is the accept page on one of `hosts`.
    public static func token(from url: URL, hosts: [String]) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(),
              hosts.contains(where: { $0.lowercased() == host }),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.path == path || components.path == path + "/"
        else { return nil }
        let token = components.queryItems?
            .first { $0.name == "invite" }?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token, !token.isEmpty else { return nil }
        return token
    }
}

/// Reads a date poll out of its page's link, `/apps/polls/<token>`: what the
/// organizer shares in the group chat. `/apps/polls/new` (the create page) isn't a
/// poll.
public enum GroupPollLink {
    /// The poll's token, when `url` is a poll page on one of `hosts`.
    public static func token(from url: URL, hosts: [String]) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(),
              hosts.contains(where: { $0.lowercased() == host })
        else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard segments.count == 3, segments[0] == "apps", segments[1] == "polls" else { return nil }
        let token = segments[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token != "new" else { return nil }
        return token
    }
}
