import Foundation

/// What a business looks like before anything about it has loaded: its name,
/// its mark and its brand (colour scheme and theme tokens). Kept on the
/// device by handle (``BusinessIdentityStore``), so every app opens a
/// business it has seen before in that business's own colours, name and
/// mark from the first frame — never Sessions' neutral light theme first,
/// then the brand flashing in once the network answers.
///
/// Unlike the response cache, it is the same whoever is signed in (a sign-in
/// changes the viewer, and with it every cached response), and it doesn't
/// expire: a business's brand rarely changes, and the next load refreshes it.
public struct BusinessIdentity: Codable, Hashable, Sendable {
    public var handle: String
    public var name: String
    /// Root-relative or absolute, as the API serves it.
    public var iconURL: URL?
    public var colorScheme: BrandTheme.ColorScheme
    public var tokens: [BrandTheme.Token]

    public init(handle: String, name: String, iconURL: URL?, brand: BrandTheme) {
        self.handle = handle.lowercased()
        self.name = name
        self.iconURL = iconURL
        self.colorScheme = brand.colorScheme
        self.tokens = brand.tokenList
    }

    /// The business's brand, made again from its kept tokens.
    public var brand: BrandTheme { BrandTheme(colorScheme: colorScheme, tokens: tokens) }
}

/// The last ``BusinessIdentity`` seen for each business, on disk in
/// Application Support (kept, unlike Caches, until the app is deleted). A
/// white-label build also carries its own business's identity, baked into
/// its Info.plist (`SessionsBakedBusinessIdentity`, base64 JSON) by
/// `scripts/white-label/build.ts`, so even its very first launch opens in
/// the business's colours. Reads are small and synchronous, for a first
/// frame.
@MainActor
public enum BusinessIdentityStore {
    private static var memory: [String: BusinessIdentity] = [:]
    private static var missing: Set<String> = []

    private static let directory: URL? = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appending(path: "BusinessIdentities", directoryHint: .isDirectory)

    private static func file(_ key: String) -> URL? {
        let safe = key.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !safe.isEmpty else { return nil }
        return directory?.appending(path: "\(safe).json")
    }

    /// The identity the build was made with, if it's a white-label build.
    private static let baked: BusinessIdentity? = {
        guard let encoded = Bundle.main.object(forInfoDictionaryKey: "SessionsBakedBusinessIdentity") as? String,
              !encoded.isEmpty,
              let data = Data(base64Encoded: encoded)
        else { return nil }
        return try? JSONDecoder().decode(BusinessIdentity.self, from: data)
    }()

    /// The business's identity as last seen here, else as the build baked it.
    public static func load(handle: String) -> BusinessIdentity? {
        let key = handle.lowercased()
        guard !key.isEmpty else { return nil }
        if let kept = memory[key] { return kept }
        if !missing.contains(key),
           let file = file(key),
           let data = try? Data(contentsOf: file),
           let identity = try? JSONDecoder().decode(BusinessIdentity.self, from: data) {
            memory[key] = identity
            return identity
        }
        missing.insert(key)
        if let baked, baked.handle == key { return baked }
        return nil
    }

    /// Keeps `identity` for its business; the same identity again is a no-op.
    public static func save(_ identity: BusinessIdentity) {
        let key = identity.handle
        guard !key.isEmpty, memory[key] != identity else { return }
        memory[key] = identity
        missing.remove(key)
        guard let directory, let file = file(key),
              let data = try? JSONEncoder().encode(identity)
        else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
