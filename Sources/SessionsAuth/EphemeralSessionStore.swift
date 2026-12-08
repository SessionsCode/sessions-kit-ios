import Foundation

/// A session held in memory only, for a sign-in that must leave nothing on the
/// device: the kiosk's staff setup. Nothing here reaches the keychain, and the
/// session goes when this store does.
public actor EphemeralSessionStore: SessionStore {
    private var session: AuthSession?
    private var owed: [String] = []

    public init() {}

    public func current() -> AuthSession? { session }
    public func save(_ session: AuthSession) { self.session = session }
    public func clear() { session = nil }
    public func owedSignOuts() -> [String] { owed }
    public func setOwedSignOuts(_ tokens: [String]) { owed = tokens }
}
