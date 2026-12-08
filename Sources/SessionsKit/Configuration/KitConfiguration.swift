import Foundation
import SwiftUI

/// What a `.sessions(…)` (or `Sessions.configure`, or the Info.plist)
/// says: one partial layer each. Layers stack — an inner `.sessions(…)` over
/// an outer one, the code over the plist — and the first that sets a value
/// wins, as nested `<sessions-context>` elements do on the web.
struct KitConfiguration: Hashable, Sendable {
    /// The business this layer names.
    var business: Business?
    var theme: SessionsTheme?
    var applePayMerchantID: String?

    /// A business as a layer names it.
    enum Business: Hashable, Sendable {
        /// A handle, normalized (see ``KitConfiguration/normalizedHandle(_:)``).
        case handle(String)
        /// Something that isn't a handle. It is a mistake to report, not a
        /// reason to show another business: the elements draw nothing.
        case invalid(String)
    }

    init(
        business: String? = nil,
        theme: SessionsTheme? = nil,
        applePayMerchantID: String? = nil
    ) {
        self.business = business.flatMap(Self.business)
        self.theme = theme
        self.applePayMerchantID = applePayMerchantID.flatMap(Self.nonBlank)
    }

    /// The valid handle, when this (merged) configuration has one.
    var handle: String? {
        if case .handle(let handle) = business { return handle }
        return nil
    }

    /// The Info.plist's zero-code configuration: `SessionsBusiness` (a
    /// handle, with or without `@`) and `SessionsApplePayMerchantID`.
    static func infoPlist(_ info: [String: Any]?) -> KitConfiguration {
        KitConfiguration(
            business: info?["SessionsBusiness"] as? String,
            applePayMerchantID: info?["SessionsApplePayMerchantID"] as? String
        )
    }

    static var mainBundle: KitConfiguration { infoPlist(Bundle.main.infoDictionary) }

    /// This layer over `fallback`: each value from here when set, else from
    /// `fallback`.
    func over(_ fallback: KitConfiguration?) -> KitConfiguration {
        guard let fallback else { return self }
        var merged = self
        merged.business = business ?? fallback.business
        merged.theme = theme ?? fallback.theme
        merged.applePayMerchantID = applePayMerchantID ?? fallback.applePayMerchantID
        return merged
    }

    /// A handle's legal shape: the server's business-app handle pattern
    /// (and Android's `KitConfig`).
    private static func isHandleShaped(_ value: String) -> Bool {
        value.wholeMatch(of: /[a-z0-9](?:[a-z0-9_-]*[a-z0-9])?/) != nil
    }

    /// The handle as the server keys businesses. Trimmed; a Sessions link —
    /// with a scheme, or starting with its host (`go.sessions.website/@h`) —
    /// gives its first path segment; then the surrounding slashes go, one
    /// leading `@` is optional, and it's lowercased. Nil when what's left
    /// isn't handle-shaped. The rules and cases are shared with Android
    /// (`handle-fixtures.json`).
    static func normalizedHandle(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let scheme = value.range(of: "://") {
            value = firstPathSegment(String(value[scheme.upperBound...]))
        } else if let slash = value.firstIndex(of: "/"), value[..<slash].contains(".") {
            // A link without its scheme: a host, then the path.
            value = firstPathSegment(value)
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if value.hasPrefix("@") { value.removeFirst() }
        value = value.lowercased()
        return isHandleShaped(value) ? value : nil
    }

    /// The first path segment after the host in `hostAndPath`.
    private static func firstPathSegment(_ hostAndPath: String) -> String {
        let path = hostAndPath.drop { $0 != "/" }.dropFirst()
        return String(path.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
    }

    private static func business(_ raw: String) -> Business? {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        return normalizedHandle(raw).map(Business.handle) ?? .invalid(raw)
    }

    private static func nonBlank(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Which Sessions deployment the kit talks to: production, or — in a debug
/// build launched with `-SessionsDebugPreview <token>` (and optionally
/// `-SessionsDebugHost <host>`) — a pull request's preview, as the Sessions
/// apps' `DebugLaunch` does. Internal: kept out of the public API.
struct SessionsEnvironment: Hashable, Sendable {
    /// The Sessions Go host serving the public API.
    var host: String
    /// A preview deploy's `?debug=` token, routing every request to it.
    var previewToken: String?

    static let production = SessionsEnvironment(host: "go.sessions.website")

    var origin: URL { URL(string: "https://\(host)")! }

    var graphQLEndpoint: URL {
        var components = URLComponents(url: origin.appending(path: "api/graphql"), resolvingAgainstBaseURL: false)!
        if let previewToken { components.queryItems = [URLQueryItem(name: "debug", value: previewToken)] }
        return components.url!
    }

    /// The keychain service a business's session is kept under: one per
    /// business and environment, so a preview's session never meets
    /// production's — `website.sessions.kit.<host>[.preview].<business>`.
    func keychainService(business: String) -> String {
        "website.sessions.kit.\(host)\(previewToken == nil ? "" : ".preview").\(business)"
    }

    static func launch(_ defaults: UserDefaults = .standard) -> SessionsEnvironment {
        var environment = SessionsEnvironment.production
        #if DEBUG
        if let host = defaults.string(forKey: "SessionsDebugHost"), !host.isEmpty { environment.host = host }
        if let token = defaults.string(forKey: "SessionsDebugPreview"), !token.isEmpty { environment.previewToken = token }
        #endif
        return environment
    }
}

extension EnvironmentValues {
    /// The `.sessions(…)` layers above this view, merged.
    @Entry var kitConfiguration: KitConfiguration? = nil
}
