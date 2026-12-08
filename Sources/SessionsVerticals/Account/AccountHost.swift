import Foundation
import Observation
import SessionsGraphQL
import SessionsModels

/// Everything the shared account screens need from the app that hosts them,
/// beside the ``VerticalsHost`` they also read (its client, Stripe and money
/// formatting).
///
/// White label and Go each build one and inject it with `.environment(host)`
/// on the account stack. Kept apart from `VerticalsHost` so the account area
/// can grow without touching the type every vertical shares.
@MainActor
@Observable
public final class AccountHost {
    /// The public-schema client for `go.sessions.*/api/graphql`.
    public let client: GraphQLClient
    /// The site the API is served from (`https://go.sessions.website`), for
    /// resolving the host-relative image URLs it returns.
    public let origin: URL
    /// The WebAuthn relying party a new passkey is created for — the
    /// `webcredentials` domain both apps are associated with.
    public let relyingPartyIdentifier: String
    /// Whether the app can make and use passkeys. An app that isn't
    /// associated with Sessions' `webcredentials` (Sessions Kit, inside a
    /// business's own app) can't, so the settings leave the section out.
    public let supportsPasskeys: Bool
    /// Limit purchases and preferences to this business (white label); nil
    /// for every business (Go).
    public let businessId: ID?

    private let profileChanged: @MainActor () async -> Void
    private let payment: @MainActor (PaymentRequest) async -> PaymentPresentation
    /// Asks for notification permission and registers this device for push;
    /// nil where the app does not send pushes.
    let enablePush: (@MainActor () async -> Void)?

    public init(
        client: GraphQLClient,
        origin: URL,
        relyingPartyIdentifier: String,
        supportsPasskeys: Bool = true,
        businessId: ID? = nil,
        onProfileChanged: @escaping @MainActor () async -> Void,
        presentPayment: @escaping @MainActor (PaymentRequest) async -> PaymentPresentation,
        enablePush: (@MainActor () async -> Void)? = nil
    ) {
        self.client = client
        self.origin = origin
        self.relyingPartyIdentifier = relyingPartyIdentifier
        self.supportsPasskeys = supportsPasskeys
        self.businessId = businessId
        self.profileChanged = onProfileChanged
        self.payment = presentPayment
        self.enablePush = enablePush
    }

    /// Tells the app its viewer's name, email or language moved, so whatever
    /// it shows of them (a header, the sign-in summary) is read again.
    func didChangeProfile() async { await profileChanged() }

    /// Presents Stripe for a server-minted intent.
    func presentPayment(_ request: PaymentRequest) async -> PaymentPresentation {
        await payment(request)
    }
}
