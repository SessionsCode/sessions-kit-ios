import Foundation

/// Marketing attribution captured from the links that open a buyer app — the
/// native twin of the web's attribution rules, with the same
/// rules so an order reads the same source whichever client placed it.
///
/// Each app hands every URL that reaches it (a universal link, a tapped
/// notification, the `-deepLink` launch argument) to
/// `AttributionStore.shared.capture(_:)` from its one `openLink` entry point.
/// A link carrying `utm_*` labels or an ad click ID is a *sourced* touch: it
/// sets the first touch when there is none (kept 90 days) and always replaces
/// the last touch (kept 30 days). Every buyer `checkout` sends both back as
/// its `attribution` argument; the server classifies them.
///
/// `AttributionTouchInput`: one captured touch. A native app has no referrer,
/// so `referrerHost` is only set by Sessions Go's discovery touch.
public struct AttributionTouch: Codable, Sendable, Equatable {
    public var source: String?
    public var medium: String?
    public var campaign: String?
    public var term: String?
    public var content: String?
    public var referrerHost: String?
    public var landingPath: String?
    public var landingHost: String?
    /// The ad-network click ID the link carried, if any.
    public var click: AttributionClick?

    public init(
        source: String? = nil,
        medium: String? = nil,
        campaign: String? = nil,
        term: String? = nil,
        content: String? = nil,
        referrerHost: String? = nil,
        landingPath: String? = nil,
        landingHost: String? = nil,
        click: AttributionClick? = nil
    ) {
        self.source = source
        self.medium = medium
        self.campaign = campaign
        self.term = term
        self.content = content
        self.referrerHost = referrerHost
        self.landingPath = landingPath
        self.landingHost = landingHost
        self.click = click
    }

    private enum CodingKeys: String, CodingKey {
        case source, medium, campaign, term, content, referrerHost, landingPath, landingHost, click
        // Touches stored before the click ID became one nested field.
        case clickIdParameter, clickId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        medium = try container.decodeIfPresent(String.self, forKey: .medium)
        campaign = try container.decodeIfPresent(String.self, forKey: .campaign)
        term = try container.decodeIfPresent(String.self, forKey: .term)
        content = try container.decodeIfPresent(String.self, forKey: .content)
        referrerHost = try container.decodeIfPresent(String.self, forKey: .referrerHost)
        landingPath = try container.decodeIfPresent(String.self, forKey: .landingPath)
        landingHost = try container.decodeIfPresent(String.self, forKey: .landingHost)
        // A partial click (no parameter or id) is dropped, keeping the rest of the touch.
        if let click = (try? container.decodeIfPresent(AttributionClick.self, forKey: .click)) ?? nil {
            self.click = click
        } else if let parameter = try container.decodeIfPresent(String.self, forKey: .clickIdParameter),
                  let id = try container.decodeIfPresent(String.self, forKey: .clickId) {
            click = AttributionClick(parameter: parameter, id: id)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(medium, forKey: .medium)
        try container.encodeIfPresent(campaign, forKey: .campaign)
        try container.encodeIfPresent(term, forKey: .term)
        try container.encodeIfPresent(content, forKey: .content)
        try container.encodeIfPresent(referrerHost, forKey: .referrerHost)
        try container.encodeIfPresent(landingPath, forKey: .landingPath)
        try container.encodeIfPresent(landingHost, forKey: .landingHost)
        try container.encodeIfPresent(click, forKey: .click)
    }

    /// Ad-network click IDs, in the order one is kept when a URL carries
    /// several. Keys match case-insensitively (Snapchat sends `ScCid`); the
    /// server holds the same list.
    public static let clickIdParameters = [
        "gclid", "gbraid", "wbraid", "dclid", "msclkid", "fbclid",
        "ttclid", "li_fat_id", "epik", "sccid", "twclid", "rdt_cid",
    ]

    /// Whether the touch names a source: a campaign label or a click ID.
    /// Only a sourced touch is recorded.
    public var isSourced: Bool {
        source != nil || medium != nil || campaign != nil || click != nil
    }

    /// The touch a link carries, or nil when it names no source (a plain
    /// invite or account link records nothing).
    public static func from(_ url: URL) -> AttributionTouch? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // First value per key wins, keys compared lowercased. Decoded as a
        // form query (`+` is a space), the way the web's URLSearchParams reads it.
        var byKey: [String: String] = [:]
        for item in components.percentEncodedQueryItems ?? [] {
            guard let key = formDecoded(item.name)?.lowercased() else { continue }
            if byKey[key] == nil { byKey[key] = formDecoded(item.value ?? "") ?? "" }
        }
        var touch = AttributionTouch(
            source: nonEmpty(byKey["utm_source"]),
            medium: nonEmpty(byKey["utm_medium"]),
            campaign: nonEmpty(byKey["utm_campaign"]),
            term: nonEmpty(byKey["utm_term"]),
            content: nonEmpty(byKey["utm_content"]),
            landingPath: nonEmpty(url.path(percentEncoded: false)),
            landingHost: nonEmpty(url.host(percentEncoded: false))
        )
        touch.click = click(in: byKey)
        return touch.isSourced ? touch : nil
    }

    /// The first click ID present whose value is an opaque token; anything
    /// else (too long, odd characters) is dropped rather than stored.
    static func click(in byKey: [String: String]) -> AttributionClick? {
        for parameter in clickIdParameters {
            if let value = nonEmpty(byKey[parameter]), isClickIdToken(value) {
                return AttributionClick(parameter: parameter, id: value)
            }
        }
        return nil
    }

    /// `^[A-Za-z0-9._~-]{1,512}$`.
    static func isClickIdToken(_ value: String) -> Bool {
        guard (1...512).contains(value.count) else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (
                CharacterSet.alphanumerics.contains(scalar) || "._~-".unicodeScalars.contains(scalar)
            )
        }
    }

    private static func formDecoded(_ value: String) -> String? {
        value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// `AttributionClickInput`: an ad-network click ID and the query parameter
/// that carried it (`gclid`, `fbclid`, …).
public struct AttributionClick: Codable, Sendable, Equatable {
    public var parameter: String
    public var id: String

    public init(parameter: String, id: String) {
        self.parameter = parameter
        self.id = id
    }
}

/// `AttributionInput`: the `attribution` argument of a buyer `checkout`.
public struct AttributionInput: Encodable, Sendable, Equatable {
    public var firstTouch: AttributionTouch?
    public var lastTouch: AttributionTouch?

    public init(firstTouch: AttributionTouch? = nil, lastTouch: AttributionTouch? = nil) {
        self.firstTouch = firstTouch
        self.lastTouch = lastTouch
    }
}

/// The app's two stored touches, in `UserDefaults`: one store per app.
public final class AttributionStore: @unchecked Sendable {
    /// The app's store, on `UserDefaults.standard`.
    public static let shared = AttributionStore()

    static let firstTouchKey = "sessions.attribution.first"
    static let lastTouchKey = "sessions.attribution.last"
    /// First touch survives a long consideration window.
    static let firstTouchTTL: TimeInterval = 90 * 24 * 60 * 60
    /// Last touch survives the booking flow and a few return visits.
    static let lastTouchTTL: TimeInterval = 30 * 24 * 60 * 60

    private struct Stored: Codable {
        let touch: AttributionTouch
        let at: Date
    }

    // `UserDefaults` is thread-safe; the lock keeps first-touch's
    // read-then-write from racing another capture.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Records the touch a link carries, when it carries one.
    public func capture(_ url: URL, now: Date = .now) {
        guard let touch = AttributionTouch.from(url) else { return }
        record(touch, now: now)
    }

    /// Sessions Go opening a business from Discovery — the in-app twin of the
    /// web's discovery hop. The server reads a Sessions referrer with no
    /// campaign as Sessions discovery.
    public func captureDiscovery(host: String, handle: String, now: Date = .now) {
        guard !host.isEmpty, !handle.isEmpty else { return }
        record(
            AttributionTouch(referrerHost: host, landingPath: "/@\(handle)", landingHost: host),
            now: now
        )
    }

    /// Stores a sourced touch: the first touch is written once until it
    /// expires; the last touch always takes the newest.
    public func record(_ touch: AttributionTouch, now: Date = .now) {
        lock.lock()
        defer { lock.unlock() }
        if read(Self.firstTouchKey, ttl: Self.firstTouchTTL, now: now) == nil {
            write(Self.firstTouchKey, touch, now: now)
        }
        write(Self.lastTouchKey, touch, now: now)
    }

    /// Both touches as the checkout's `attribution` argument, expired ones
    /// dropped; nil when nothing is stored, so the argument is left out.
    public func input(now: Date = .now) -> AttributionInput? {
        lock.lock()
        defer { lock.unlock() }
        let first = read(Self.firstTouchKey, ttl: Self.firstTouchTTL, now: now)
        let last = read(Self.lastTouchKey, ttl: Self.lastTouchTTL, now: now)
        guard first != nil || last != nil else { return nil }
        return AttributionInput(firstTouch: first, lastTouch: last)
    }

    private func read(_ key: String, ttl: TimeInterval, now: Date) -> AttributionTouch? {
        guard let data = defaults.data(forKey: key) else { return nil }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data),
              now.timeIntervalSince(stored.at) <= ttl else {
            defaults.removeObject(forKey: key)
            return nil
        }
        return stored.touch
    }

    private func write(_ key: String, _ touch: AttributionTouch, now: Date) {
        guard let data = try? JSONEncoder().encode(Stored(touch: touch, at: now)) else { return }
        defaults.set(data, forKey: key)
    }
}
