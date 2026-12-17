import Foundation
import SessionsModels
#if canImport(UIKit)
import SessionsVerticals
#endif

/// What a link the host hands the kit (``Sessions/handle(url:)``) opens.
enum KitLink: Hashable, Sendable {
    /// One of the business's sessions, in the session sheet.
    case session(ID)
    /// A team invite (`/teams/invite/<token>` and its kin).
    case teamInvite(String)
    /// A family invite (`/account/family/accept?invite=`).
    case familyInvite(String)
    #if canImport(UIKit)
    /// A page of the person's account with this business.
    case account(AccountLink)
    /// A gift card's link (its QR code's): the account, with Redeem gift
    /// card over it and the code filled in.
    case redeemGiftCard(code: String)
    #endif

    /// A page of the person's own, which signed out asks them in first.
    var isPersonal: Bool {
        #if canImport(UIKit)
        switch self {
        case .account, .redeemGiftCard: true
        default: false
        }
        #else
        false
        #endif
    }

    /// The link `url` is, for `business` on `host`; nil for anything the
    /// kit doesn't open (another business's page, another site, a poll).
    static func resolve(_ url: URL, host: String, business: String) -> KitLink? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        if let session = sessionID(in: url, host: host, business: business) { return .session(session) }
        #if canImport(UIKit)
        switch BuyerAppLink.parse(url, hosts: [host]) {
        case .teamInvite(let token): return .teamInvite(token)
        case .familyInvite(let token): return .familyInvite(token)
        case .groupPoll, nil: break
        }
        if let giftCard = GiftCardScan.link(url, hosts: [host]) {
            // A gift card link (`/@handle/redeem/gift-card/<code>`) is only
            // ever this business's own.
            guard giftCard.business.lowercased() == business else { return nil }
            return .redeemGiftCard(code: giftCard.code ?? "")
        }
        if let page = AccountLink.parse(url, hosts: [host]) {
            // Another business's account is that business's, not this one's.
            let owner = AccountLink.businessHandle(url, hosts: [host])?.lowercased()
            if owner == nil || owner == business { return .account(page) }
        }
        #endif
        return nil
    }

    /// The session a link to one of `business`'s sessions names —
    /// `https://go.sessions.website/@<business>/schedule/<id>`, as the web's
    /// session sheet links itself and the white label parses it — as its
    /// global ID. Nil for anything else.
    static func sessionID(in url: URL, host: String, business: String) -> ID? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host()?.lowercased() == host.lowercased() else { return nil }
        let segments = url.path(percentEncoded: false).split(separator: "/").map(String.init)
        guard segments.count == 3,
              segments[0].lowercased() == "@\(business)",
              segments[1] == "schedule",
              !segments[2].isEmpty else { return nil }
        return sessionID(segments[2])
    }

    /// A session ID as the API takes it: a raw ID becomes its global
    /// `gid://Sessions/Session/<id>`; a global one is kept.
    static func sessionID(_ raw: String) -> ID {
        globalID("Session", raw)
    }

    static func globalID(_ type: String, _ raw: String) -> ID {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("gid://") ? ID(trimmed) : ID("gid://Sessions/\(type)/\(trimmed)")
    }
}
