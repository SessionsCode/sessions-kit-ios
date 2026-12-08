#if canImport(UIKit)
import Foundation
import Observation
import SessionsAuth
import SessionsDesignSystem
import SessionsGraphQL
import SessionsVerticals

/// The buyer's session against one Sessions API: who is signed in, launch's
/// restore, the sign-in sheet's request and resumption, and sign-out — the
/// part the white label (`AppSession`) and Sessions Kit share. Each app keeps
/// what only it has (push, Spotlight, Siri, a host-handed token) in the
/// ``Hooks`` it passes.
@MainActor
@Observable
public final class BuyerSession {
    /// What an app does around the shared steps.
    public struct Hooks {
        /// Before launch reads the keychain (a debug build's sign-in link).
        public var beforeRestore: @MainActor () async -> Void = {}
        /// Launch found no session.
        public var restoredSignedOut: @MainActor () -> Void = {}
        /// `me` resolved to this person (launch, sign-in, a refresh).
        public var signedIn: @MainActor (BuyerUser) async -> Void = { _ in }
        /// The session is gone — refused by the server, or `me` came back
        /// empty. Not called for an explicit sign-out (see ``willSignOut`` and
        /// ``didSignOut``).
        public var sessionEnded: @MainActor () async -> Void = {}
        /// A refused session's token to forget. The store's own by default.
        public var forgetSession: (@MainActor () async -> Void)? = nil
        /// Before the server ends the session (push unregistration).
        public var willSignOut: @MainActor () async -> Void = {}
        /// After the sign-out.
        public var didSignOut: @MainActor () async -> Void = {}

        public init() {}
    }

    public let client: GraphQLClient
    public let authClient: AuthClient
    /// Host-relative avatars resolve against it.
    public let origin: URL

    public private(set) var phase: BuyerPhase = .launching
    /// True while the signed-in user is being resolved (launch, or just after
    /// sign-in), so screens can hold a loading state rather than flash the
    /// signed-out one.
    public private(set) var isResolvingAuth = false
    /// When non-nil, the app presents the sign-in sheet for it.
    public var pendingSignIn: BuyerSignInIntent?
    /// Why launch couldn't confirm the session, when it couldn't.
    public var loadError: String?

    @ObservationIgnored public var hooks: Hooks
    @ObservationIgnored private let tokens: any SessionStore
    /// What the viewer pressed before they were asked to sign in — run once
    /// they have, and the sheet has gone. See `SignInResumption`.
    @ObservationIgnored private let resumption = SignInResumption()

    public init(client: GraphQLClient, authClient: AuthClient, tokens: any SessionStore, origin: URL, hooks: Hooks = Hooks()) {
        self.client = client
        self.authClient = authClient
        self.tokens = tokens
        self.origin = origin
        self.hooks = hooks
    }

    public var currentUser: BuyerUser? {
        if case .signedIn(let user) = phase { return user }
        return nil
    }

    // MARK: Launch

    public func restore() async {
        // A sign-out made offline last time still needs the server to end it.
        Task { [authClient] in await authClient.settleOwedSignOuts() }
        isResolvingAuth = true
        defer { isResolvingAuth = false }
        await hooks.beforeRestore()
        // Who the kept answers are for, before any screen reads them.
        await client.primeCacheScope()
        if (try? await tokens.current()) == nil {
            phase = .anonymous
            hooks.restoredSignedOut()
            return
        }
        // Signed in last time: open on who they were, and confirm it while
        // the screens are already up, rather than holding launch on the network.
        if let cached = client.cached(MeSummaryQuery()), let user = cached.me?.user {
            phase = .signedIn(user: BuyerUser(user, origin: origin))
            isResolvingAuth = false
        }
        await loadMe()
    }

    // MARK: Signing in

    /// Called after a successful sign-in.
    public func handleSignIn() async {
        resumption.signInStarted()
        pendingSignIn = nil
        isResolvingAuth = true
        defer { isResolvingAuth = false }
        await loadMe()
        resumption.signInResolved(signedIn: currentUser != nil)
    }

    /// Presents the sign-in sheet, then runs `then` once the viewer is signed
    /// in and the sheet has gone — never if they dismiss it instead.
    public func requestSignIn(_ intent: BuyerSignInIntent = .browse, then: (@MainActor () -> Void)? = nil) {
        resumption.begin(then)
        pendingSignIn = intent
    }

    /// The app calls this from the sign-in sheet's `onDismiss`.
    public func signInSheetDidDismiss() {
        resumption.sheetDismissed()
    }

    /// Re-reads the viewer (after their name, email or language changed).
    public func refreshProfile() async {
        await loadMe()
    }

    // MARK: Signing out

    public func signOut() async {
        await hooks.willSignOut()
        try? await authClient.signOut()
        phase = .anonymous
        await hooks.didSignOut()
    }

    /// Shows the viewer signed out without asking the server — a session the
    /// app was handed and has taken back.
    public func showSignedOut() {
        phase = .anonymous
    }

    // MARK: Who is signed in

    /// Reads `me`, settling the phase: signed in as them, or — the token
    /// refused or resolving to no one — signed out.
    public func loadMe() async {
        do {
            let result = try await client.run(MeSummaryQuery())
            guard let user = result.me?.user else {
                // Token present but `me` is null — treat as signed out.
                await endSession()
                return
            }
            let summary = BuyerUser(user, origin: origin)
            // The same person again (launch confirming the kept one) leaves
            // the phase alone, so nothing keyed on it reloads.
            if currentUser != summary { phase = .signedIn(user: summary) }
            await hooks.signedIn(summary)
        } catch GraphQLClientError.unauthorized {
            await endSession()
        } catch {
            // Offline with the kept person on screen: they are still signed
            // in (the token is), so stay — the next load confirms them.
            if currentUser != nil { return }
            loadError = error.sessionsFriendlyMessage
            phase = .anonymous
        }
    }

    private func endSession() async {
        if let forget = hooks.forgetSession {
            await forget()
        } else {
            try? await tokens.clear()
        }
        phase = .anonymous
        await hooks.sessionEnded()
    }
}
#endif
