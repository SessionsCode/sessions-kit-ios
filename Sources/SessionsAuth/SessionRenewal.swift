import Foundation
import SessionsGraphQL

/// Keeps a native app's session token fresh, and ends the session on the
/// server at sign-out.
///
/// A session token is accepted for 15 minutes. `token()` renews it shortly
/// before that, and `refresh(rejected:)` after the server refuses one that
/// lapsed anyway. Every `GraphQLClient` an app makes should share one of
/// these (`GraphQLClient(endpoint:renewal:)`), so a token is only ever renewed
/// once: a token renews once, and past a one-minute grace, presenting it again
/// signs the session out everywhere.
public actor SessionRenewal {
    /// Renew this long before `exp`, inside the server's one-minute grace.
    static let renewAhead: TimeInterval = 60

    private let tokens: any SessionStore
    /// Unauthenticated: the renewal and sign-out name their own credential.
    private let client: GraphQLClient
    private let now: @Sendable () -> Date

    /// - Parameter endpoint: the app's root GraphQL endpoint.
    public init(
        endpoint: URL,
        tokens: any SessionStore,
        session: URLSession = GraphQLClient.cookielessSession
    ) {
        self.init(endpoint: endpoint, tokens: tokens, session: session, now: { Date() })
    }

    init(
        endpoint: URL,
        tokens: any SessionStore,
        session: URLSession,
        now: @escaping @Sendable () -> Date
    ) {
        self.tokens = tokens
        self.client = GraphQLClient(endpoint: endpoint, session: session)
        self.now = now
    }

    // MARK: One renewal at a time

    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    private func lock() async {
        guard locked else {
            locked = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func unlock() {
        if waiters.isEmpty {
            locked = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    // MARK: Renewal

    /// The token to send, renewed first when it's within a minute of its
    /// `exp` — the `GraphQLClient`'s `tokenProvider`. Renewing ahead saves
    /// every request that would otherwise lapse together a 401 and a resend.
    /// If the renewal can't reach the server the current token is sent as it
    /// is, and a 401 renews it again.
    public func token() async -> String? {
        guard let current = try? await tokens.current() else { return nil }
        guard
            let expiresAt = SessionToken.expiresAt(current.token),
            expiresAt.timeIntervalSince(now()) <= Self.renewAhead
        else { return current.token }

        do {
            // Refused (`nil`): still send the lapsed token, so the server
            // answers 401 and the request fails `.unauthorized`. Sending
            // nothing would run it as a signed-out guest instead.
            return try await refresh(rejected: current.token) ?? current.token
        } catch {
            return current.token
        }
    }

    /// Exchanges `rejected` — a token that lapsed or is about to — for a
    /// fresh one, persists it, and returns it; also the `GraphQLClient`'s
    /// `tokenRefresher` on a 401. Requests that lapsed together wait for the
    /// first renewal and reuse its token.
    ///
    /// Returns `nil` and forgets the session when the server refuses it —
    /// signed out, revoked, or unused for 30 days. A network failure throws and
    /// keeps the token.
    public func refresh(rejected: String) async throws -> String? {
        await lock()
        defer { unlock() }

        // Past the cache: Go, White Label and Business share one keychain
        // item, so another app may have renewed this token already. Its token
        // is then the current one, and presenting ours again would be reuse.
        guard let current = try await tokens.reload() else { return nil }
        if current.token != rejected { return current.token }

        let renewed = try await renewRetryingOnce(rejected)

        // A sign-in (or another app's sign-out) may have landed while the
        // renewal was out; it wins over the session renewed here.
        let latest = try await tokens.reload()
        guard latest?.token == rejected else { return latest?.token }

        guard let renewed else {
            try await tokens.clear()
            return nil
        }
        try await tokens.save(
            AuthSession(token: renewed, userId: current.userId, businessId: current.businessId)
        )
        return renewed
    }

    /// Forgets the session here, then ends it on the server. A token that's
    /// only deleted locally stays renewable for 30 days, so a copy of it would
    /// outlive the sign-out. The token is kept as a sign-out owed
    /// (`SessionStore.owedSignOuts()`) until the server ends it, so a sign-out
    /// made offline — or cut off part way — is ended by
    /// `settleOwedSignOuts()` once the server can be reached.
    public func signOut() async throws {
        // Under the renewal lock, so a renewal already in flight lands first
        // and is the token revoked — not saved back after the clear.
        await lock()
        let session: AuthSession?
        do {
            session = try await tokens.reload()
            try await tokens.clear()
            if let session {
                var owed = (try? await tokens.owedSignOuts()) ?? []
                if !owed.contains(session.token) { owed.append(session.token) }
                try? await tokens.setOwedSignOuts(Array(owed.suffix(Self.owedSignOutLimit)))
            }
        } catch {
            unlock()
            throw error
        }
        unlock()

        guard let session else { return }
        let ending = await end(session.token)
        try? await updateOwedSignOuts { Self.record(ending, of: session.token, in: &$0) }
        if ending == .ended {
            // Reached the server, so any earlier offline sign-out can be
            // settled now too.
            await settleOwedSignOuts()
        }
    }

    /// Ends on the server every sign-out that couldn't reach it before — the
    /// apps call this at launch, and a sign-out that gets through does too.
    /// Each owed token is forgotten once the server ends it or refuses it as
    /// already over; one that still can't reach the server stays owed, along
    /// with the rest, for the next try.
    public func settleOwedSignOuts() async {
        guard !settling else { return }
        settling = true
        defer { settling = false }

        guard let owed = try? await tokens.owedSignOuts(), !owed.isEmpty else { return }
        var endings: [(token: String, ending: Ending)] = []
        for token in owed {
            let ending = await end(token)
            endings.append((token, ending))
            // Offline again: leave the rest for the next try.
            if case .owed(_, offline: true) = ending { break }
        }
        try? await updateOwedSignOuts { owed in
            for (token, ending) in endings { Self.record(ending, of: token, in: &owed) }
        }
    }

    /// Updates the owed sign-outs with how ending `token` went.
    private static func record(_ ending: Ending, of token: String, in owed: inout [String]) {
        switch ending {
        case .ended:
            owed.removeAll { $0 == token }
        case let .owed(still, _) where still != token:
            // A renewal got through and rotated the session: `token` is spent,
            // and it's the renewal that still needs ending.
            owed.removeAll { $0 == token }
            if !owed.contains(still) { owed.append(still) }
        case .owed:
            if !owed.contains(token) { owed.append(token) }
        }
    }

    /// Set while `settleOwedSignOuts()` runs, so a second call doesn't revoke
    /// the same tokens alongside it.
    private var settling = false

    /// Most owed sign-outs kept; past it, the oldest lapse on their own.
    static let owedSignOutLimit = 10

    /// Edits the owed sign-outs under the renewal lock, so a sign-out and a
    /// settle finishing together don't each write over the other's change.
    /// The lock (and `settling`) is per process: Go, white label and Business
    /// share the keychain item, so two of them writing at the same moment can
    /// still drop the other's change; that token then lapses on its own.
    private func updateOwedSignOuts(_ change: (inout [String]) -> Void) async throws {
        await lock()
        defer { unlock() }
        var owed = try await tokens.owedSignOuts()
        change(&owed)
        try await tokens.setOwedSignOuts(Array(owed.suffix(Self.owedSignOutLimit)))
    }

    private enum Ending: Equatable {
        /// Signed out on the server, or the server refused to renew it: the
        /// session is over.
        case ended
        /// Anything else — offline, a server error, an answer that isn't the
        /// server's (a captive portal, an edge challenge). This token still
        /// needs ending; `offline` when the server couldn't be reached at all.
        case owed(String, offline: Bool)
    }

    /// Signs `token`'s session out on the server. Only a sign-out the server
    /// confirms, or a renewal it refuses, ends a session; every other outcome
    /// leaves it owed, since forgetting a token the server still accepts is
    /// the one thing this mustn't do.
    private func end(_ token: String) async -> Ending {
        do {
            try await revoke(token)
            return .ended
        } catch GraphQLClientError.unauthorized {
            // Lapsed: the server only reads a token it still accepts, so renew
            // it once and sign out the renewal. Refused means the session is
            // already over.
            let renewed: String?
            do {
                renewed = try await renewRetryingOnce(token)
            } catch {
                return .owed(token, offline: Self.isOffline(error))
            }
            guard let renewed else { return .ended }
            do {
                try await revoke(renewed)
                return .ended
            } catch {
                return .owed(renewed, offline: Self.isOffline(error))
            }
        } catch {
            return .owed(token, offline: Self.isOffline(error))
        }
    }

    /// The server couldn't be reached at all, so the rest of the owed
    /// sign-outs wouldn't reach it either.
    static func isOffline(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if case .transport = error as? GraphQLClientError { return true }
        return false
    }

    /// A renewal whose response is lost may still have rotated the session,
    /// so the token this app holds is now its *previous* generation —
    /// accepted for one minute, then treated as stolen. Trying again straight
    /// away lands inside that minute and gets the renewal back; leaving it to
    /// the next 401 risks signing the viewer out everywhere.
    private func renewRetryingOnce(_ token: String) async throws -> String? {
        do {
            return try await renew(token)
        } catch GraphQLClientError.transport {
            return try await renew(token)
        }
    }

    private func renew(_ token: String) async throws -> String? {
        try await client.run(
            RefreshSession(variables: .init(token: token)),
            credential: .none
        ).refreshSession.token
    }

    /// Throws unless the server confirms the sign-out: a payload error leaves
    /// the token owed rather than forgotten.
    /// Who the app's answers are kept for (``GraphQLResponseCache``): the
    /// signed-in user's id, else the signed-out scope.
    public func cacheScope() async -> String {
        (try? await tokens.current())?.userId.rawValue ?? GraphQLResponseCache.signedOutScope
    }

    private func revoke(_ token: String) async throws {
        let result = try await client.run(SignOut(), credential: .token(token))
        if !result.signOut.errors.isEmpty { throw SignOutNotConfirmed() }
    }
}

extension GraphQLClient {
    /// A client that sends the app's session token, renewing it through the
    /// app's one shared `renewal`.
    public init(
        endpoint: URL,
        renewal: SessionRenewal,
        session: URLSession = GraphQLClient.cookielessSession
    ) {
        self.init(
            endpoint: endpoint,
            tokenProvider: { await renewal.token() },
            tokenRefresher: { try await renewal.refresh(rejected: $0) },
            session: session,
            cacheScope: { await renewal.cacheScope() }
        )
    }
}

/// The server answered a sign-out with an error rather than confirming it.
struct SignOutNotConfirmed: Error {}

// MARK: - Operations

struct RefreshSession: GraphQLOperation {
    static let operationName = "RefreshSession"
    static let document = """
    mutation RefreshSession($token: String!) {
      refreshSession(token: $token) {
        token
        errors { field message }
      }
    }
    """

    struct Variables: Encodable, Sendable {
        let token: String
    }

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let token: String?
            let errors: [OperationError]
        }
        let refreshSession: Payload
    }

    let variables: Variables
}

struct SignOut: GraphQLOperation {
    static let operationName = "SignOut"
    static let document = """
    mutation SignOut {
      signOut { errors { message } }
    }
    """

    struct Variables: Encodable, Sendable {}

    struct Data: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            let errors: [OperationError]
        }
        let signOut: Payload
    }

    let variables = Variables()
}
