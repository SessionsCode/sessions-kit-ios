import Foundation

/// Where the signed-in `AuthSession` is kept; `TokenStore` on a device.
public protocol SessionStore: Sendable {
    func current() async throws -> AuthSession?
    /// The session as storage holds it now, past any cache — what another
    /// app sharing the same keychain item may have changed since.
    func reload() async throws -> AuthSession?
    func save(_ session: AuthSession) async throws
    func clear() async throws
    /// Signed-out tokens whose server sign-out never got through — the device
    /// was offline — so the server would still renew them. Kept apart from
    /// the session, so a new sign-in doesn't overwrite them, until
    /// `SessionRenewal.settleOwedSignOuts()` ends them.
    func owedSignOuts() async throws -> [String]
    func setOwedSignOuts(_ tokens: [String]) async throws
}

extension SessionStore {
    public func reload() async throws -> AuthSession? { try await current() }
}

public actor TokenStore: SessionStore {
    private let keychain: KeychainStore
    private let sessionKey = "authSession"
    private let owedSignOutsKey = "owedSignOuts"
    private var cached: AuthSession?

    /// - Parameters:
    ///   - service: `kSecAttrService` value — namespaces entries within the
    ///     app/group. Apps that should share a single session must use the
    ///     same `service` and `accessGroup`.
    ///   - accessGroup: Optional keychain access group (with team prefix,
    ///     e.g. `"G8U72MPU96.website.sessions.shared"`) declared in the app's
    ///     `keychain-access-groups` entitlement. When nil, the token lives in
    ///     the app's private keychain and is not shared.
    public init(service: String, accessGroup: String? = nil) {
        self.keychain = KeychainStore(service: service, accessGroup: accessGroup)
    }

    public func current() async throws -> AuthSession? {
        if let cached { return cached }
        guard let raw = try await keychain.read(key: sessionKey) else { return nil }
        guard let data = raw.data(using: .utf8) else { return nil }
        let session = try JSONDecoder().decode(AuthSession.self, from: data)
        cached = session
        return session
    }

    public func reload() async throws -> AuthSession? {
        cached = nil
        return try await current()
    }

    public func save(_ session: AuthSession) async throws {
        let data = try JSONEncoder().encode(session)
        guard let string = String(data: data, encoding: .utf8) else { return }
        try await keychain.write(string, key: sessionKey)
        cached = session
    }

    public func clear() async throws {
        try await keychain.delete(key: sessionKey)
        cached = nil
    }

    public func owedSignOuts() async throws -> [String] {
        guard let raw = try await keychain.read(key: owedSignOutsKey) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: Data(raw.utf8))) ?? []
    }

    public func setOwedSignOuts(_ tokens: [String]) async throws {
        guard !tokens.isEmpty else {
            try await keychain.delete(key: owedSignOutsKey)
            return
        }
        let data = try JSONEncoder().encode(tokens)
        try await keychain.write(String(decoding: data, as: UTF8.self), key: owedSignOutsKey)
    }

    public func token() async -> String? {
        (try? await current())?.token
    }
}
