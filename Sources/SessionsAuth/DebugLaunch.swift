import Foundation
import SessionsAuth
import SessionsGraphQL
import SessionsModels

/// Routes an API URL to a preview deployment by carrying the preview's `?debug=` token
/// on the URL itself, so the branch is re-asserted per request — the apps send
/// no cookie to hold it. Nil leaves the URL as it was.
public func previewRouted(_ url: URL, token: String?) -> URL {
    guard let token, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
    components.queryItems = (components.queryItems ?? []).filter { $0.name != "debug" }
        + [URLQueryItem(name: "debug", value: token)]
    return components.url ?? url
}

#if DEBUG
/// What a debug build was launched with, so it can be pointed at a preview
/// deployment and signed in as a test business's owner without typing anything:
///
///     xcrun simctl launch booted <bundle id> \
///       -SessionsDebugPreview <preview token> \
///       -SessionsDebugBusiness <business handle> \
///       -SessionsDebugSignIn <sign-in link token> \
///       -SessionsDebugOpen <url>
///
/// `-SessionsDebugOpen` hands a Sessions URL (absolute, or a path such as
/// `/@handle/schedule/<id>` on the app's own host) to the app's link router
/// once, after the debug sign-in and business have settled, as if the person
/// had followed it as a universal link — for scripted screenshots of any
/// screen the router reaches. A shape the router doesn't read opens where any
/// such link does (the in-app browser).
///
/// White label opens the business as if it were picked in Settings; Sessions
/// Go, which spans businesses, pushes that business's page; ScoreKeep, which
/// links only `SessionsAuth`, routes its Sessions tab and signs it in. Lives
/// here rather than in `SessionsAccount` so ScoreKeep can share it. Launch arguments
/// land in `UserDefaults`' argument domain for that launch only, so a plain
/// relaunch is the production app again (still signed in).
public enum DebugLaunch {
    /// The preview `?debug=` token.
    public static var previewToken: String? { argument("SessionsDebugPreview") }
    /// The business handle to open.
    public static var businessHandle: String? { argument("SessionsDebugBusiness")?.lowercased() }
    /// The token from a test sign-in link's URL (the part after
    /// `/auth/sign-in/redeem/`), redeemed once at launch.
    public static var signInLinkToken: String? { argument("SessionsDebugSignIn") }
    /// The raw `-SessionsDebugOpen` value: a URL, or a path on the app's host.
    public static var openURL: String? { argument("SessionsDebugOpen") }

    @MainActor private static var openedURL = false

    /// `-SessionsDebugOpen` as an absolute URL, a bare path resolved against
    /// `https://<host>` — returned once per launch, so a view that appears
    /// again doesn't open it twice.
    @MainActor public static func takeOpenURL(host: String) -> URL? {
        guard !openedURL, let raw = openURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let base = URL(string: "https://\(host)"),
              let url = URL(string: raw, relativeTo: base)?.absoluteURL
        else { return nil }
        openedURL = true
        return url
    }

    private static func argument(_ key: String) -> String? {
        guard let value = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? String,
              !value.isEmpty
        else { return nil }
        return value
    }

    /// Signs in as a test business's owner from a sign-in link's token, the
    /// way following the link signs a browser in, and stores the session.
    /// Returns the reason when the link is refused.
    public static func redeemSignInLink(_ token: String, client: GraphQLClient, tokens: any SessionStore) async -> String? {
        do {
            let payload = try await client.run(
                RedeemAgentSandboxSignInLinkMutation(variables: .init(token: token))
            ).redeemAgentSandboxSignInLink
            guard let token = payload.token, let userId = payload.user?.id else {
                return payload.errors.first?.message ?? "The sign-in link was refused."
            }
            try await tokens.save(AuthSession(token: token, userId: userId))
            return nil
        } catch {
            return String(describing: error)
        }
    }
}

/// Redeems a test business owner's sign-in link for a session — a debug build's
/// `-SessionsDebugSignIn` launch argument. See `DebugLaunch`.
struct RedeemAgentSandboxSignInLinkMutation: GraphQLOperation {
    static let operationName = "RedeemAgentSandboxSignInLink"
    static let document = """
    mutation RedeemAgentSandboxSignInLink($token: String!) {
      redeemAgentSandboxSignInLink(token: $token) {
        token
        user { id }
        errors { message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let token: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct User: Decodable, Sendable { let id: ID }
            struct Error: Decodable, Sendable { let message: String }
            let token: String?
            let user: User?
            let errors: [Error]
        }
        let redeemAgentSandboxSignInLink: Payload
    }

    let variables: Variables
}
#endif
