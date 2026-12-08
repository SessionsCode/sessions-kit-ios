import CryptoKit
import Foundation

/// An operation whose last good answer the apps keep, so a screen that has
/// loaded before opens on it at once and refreshes in place — stale while it
/// revalidates — instead of drawing a skeleton every time.
///
/// Opt in only for reads a screen opens on (a home page, the account, the
/// business's brand); a mutation or a one-off lookup never conforms.
public protocol CachedGraphQLOperation: GraphQLOperation {
    /// How old a kept answer may be and still be drawn while the fresh one
    /// loads. A day by default: the network answer replaces it either way.
    static var cacheMaxAge: TimeInterval { get }
}

public extension CachedGraphQLOperation {
    static var cacheMaxAge: TimeInterval { 24 * 60 * 60 }
}

/// The kept answers, in memory and in the app's Caches directory (which the
/// system may empty; nothing here is the only copy of anything).
///
/// Each answer is filed under the viewer it was fetched for — the signed-in
/// user's id, or ``signedOutScope`` — so one account's data can never be
/// drawn for another. Until the client has resolved who is signed in (see
/// ``GraphQLClient/primeCacheScope()``) synchronous reads return nothing.
public final class GraphQLResponseCache: @unchecked Sendable {
    public static let shared = GraphQLResponseCache(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GraphQLResponses", isDirectory: true)
    )

    /// The scope answers fetched with no one signed in are filed under.
    public static let signedOutScope = "signed-out"

    private struct Entry {
        let body: Data
        let storedAt: Date
    }

    private let lock = NSLock()
    private var memory: [String: Entry] = [:]
    private var scope: String?
    private let directory: URL?
    private let now: @Sendable () -> Date

    /// Who the answers on disk were filed under, kept beside them: a viewer
    /// that changed while the app wasn't watching (a token cleared by renewal,
    /// or another app on the shared keychain signing in or out) is caught on
    /// the next launch, not just a switch made in this process.
    private var storedScope: String?

    /// `directory` nil keeps answers in memory only (tests).
    public init(directory: URL?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            storedScope = (try? String(contentsOf: directory.appendingPathComponent(Self.scopeFileName), encoding: .utf8))
                .flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    /// Not a SHA-256 hex key, so it never collides with an answer.
    static let scopeFileName = ".scope"

    /// Who answers are being read for now; `nil` until it is known.
    public var currentScope: String? {
        lock.withLock { scope }
    }

    /// Records who is signed in. A change of viewer drops every kept answer,
    /// so nothing of the last account outlives the switch on disk either.
    public func setScope(_ newScope: String) {
        let (changed, persist): (Bool, Bool) = lock.withLock {
            defer { scope = newScope }
            let previous = scope ?? storedScope
            return (previous != nil && previous != newScope, storedScope != newScope)
        }
        if changed { removeAll(keepingScope: true) }
        if changed || persist { writeStoredScope(newScope) }
    }

    private func writeStoredScope(_ newScope: String) {
        lock.withLock { storedScope = newScope }
        guard let directory else { return }
        try? Data(newScope.utf8).write(
            to: directory.appendingPathComponent(Self.scopeFileName),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Forgets every kept answer — on sign-out.
    public func removeAll() {
        removeAll(keepingScope: false)
    }

    private func removeAll(keepingScope: Bool) {
        lock.withLock {
            memory.removeAll()
            storedScope = nil
            if !keepingScope { scope = nil }
        }
        if let directory {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    // MARK: Keys

    static func key(endpoint: URL, scope: String, operationName: String, variables: some Encodable) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let variablesJSON = try? encoder.encode(variables) else { return nil }
        var hasher = SHA256()
        for part in [endpoint.absoluteString, scope, operationName] {
            hasher.update(data: Data(part.utf8))
            hasher.update(data: Data([0]))
        }
        hasher.update(data: variablesJSON)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Reading and writing

    /// The kept response body for `key`, if it is younger than `maxAge`.
    func body(forKey key: String, maxAge: TimeInterval) -> Data? {
        let cutoff = now().addingTimeInterval(-maxAge)
        if let entry = lock.withLock({ memory[key] }) {
            // Not `>=`: built with the 27.2 SDKs, `Date.>=` links weakly and resolves
            // to nothing on an iOS 27.2 device, crashing at 0x0. `<` is safe.
            return !(entry.storedAt < cutoff) ? entry.body : nil
        }
        guard let file = directory?.appendingPathComponent(key),
              let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let storedAt = attributes[.modificationDate] as? Date,
              let body = try? Data(contentsOf: file)
        else { return nil }
        lock.withLock { memory[key] = Entry(body: body, storedAt: storedAt) }
        return !(storedAt < cutoff) ? body : nil  // not `>=`; see above
    }

    /// Keeps `body` for `key` — unless the viewer it was asked for (`scope`)
    /// is no longer current: an answer still in flight when the account signed
    /// out or switched is dropped rather than written back after the wipe.
    func store(_ body: Data, forKey key: String, scope expected: String) {
        let storedAt = now()
        let current: Bool = lock.withLock {
            guard scope == expected else { return false }
            memory[key] = Entry(body: body, storedAt: storedAt)
            return true
        }
        guard current else { return }
        guard let file = directory?.appendingPathComponent(key) else { return }
        try? body.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try? FileManager.default.setAttributes([.modificationDate: storedAt], ofItemAtPath: file.path)
    }

    /// The kept answer to `operation` against `endpoint` for the current
    /// viewer, decoded; `nil` when there is none fresh enough, or the viewer
    /// isn't known yet.
    public func value<Op: CachedGraphQLOperation>(_ operation: Op, endpoint: URL) -> Op.Data? {
        guard let scope = currentScope,
              let key = Self.key(endpoint: endpoint, scope: scope, operationName: Op.operationName, variables: operation.variables),
              let body = body(forKey: key, maxAge: Op.cacheMaxAge),
              let decoded = try? JSONDecoder().decode(GraphQLResponse<Op.Data>.self, from: body)
        else { return nil }
        return decoded.data
    }
}
