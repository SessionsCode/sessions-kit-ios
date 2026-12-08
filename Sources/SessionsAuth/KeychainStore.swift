import Foundation
import Security

public actor KeychainStore {
    public enum KeychainError: Error, Sendable, CustomStringConvertible {
        case status(OSStatus)
        case unexpectedData

        /// For a debug build's own error line, which prints this as is: the
        /// system's sentence beside the bare status. `-34018` reads "A required
        /// entitlement isn't present": the build lost `keychain-access-groups`
        /// (`CODE_SIGNING_ALLOWED=NO` does that).
        public var description: String {
            switch self {
            case .status(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
                return "Keychain error \(status): \(message)"
            case .unexpectedData:
                return "Keychain error: the stored item isn't text"
            }
        }
    }

    private let service: String
    private let accessGroup: String?

    /// - Parameters:
    ///   - service: `kSecAttrService` — namespaces entries within the app/group.
    ///   - accessGroup: When non-nil, items are stored in the named
    ///     `keychain-access-groups` entitlement group (must include the team
    ///     prefix, e.g. `"G8U72MPU96.website.sessions.shared"`). When nil,
    ///     items live in the app's private keychain.
    public init(service: String, accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func baseQuery(key: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    public func read(key: String) throws -> String? {
        var query = baseQuery(key: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        guard let data = item as? Data, let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.unexpectedData
        }
        return string
    }

    public func write(_ value: String, key: String) throws {
        let data = Data(value.utf8)

        let query = baseQuery(key: key)

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus != errSecItemNotFound { throw KeychainError.status(updateStatus) }

        var addQuery = query
        for (k, v) in attributes { addQuery[k] = v }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError.status(addStatus) }
    }

    public func delete(key: String) throws {
        let query = baseQuery(key: key)
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound { return }
        throw KeychainError.status(status)
    }
}
