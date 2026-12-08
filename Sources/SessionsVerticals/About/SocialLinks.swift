import Foundation

/// One renderable `sessions.social.*` link — the web's `SocialLinkItem`.
///
/// Metadata stores a social link as a handle (`instagram` → `sessions`), a
/// bare origin (`website` → `example.com`) or the path after the service's
/// origin (`strava.club` → `clubs/123`), never as a URL. ``SocialLinks``
/// turns those into absolute URLs exactly the way the web's
/// `socialLinkItemsFromEntries` / `socialLinkHref` do.
public struct SocialLink: Identifiable, Sendable, Hashable {
    /// How the stored value reads as text (the web's `SocialDisplayKind`).
    public enum DisplayKind: Sendable, Hashable {
        /// `@handle` — instagram, tiktok, x, …
        case handle
        /// The bare domain — website.
        case domain
        /// An opaque path — show the field's label ("Strava Route").
        case label
    }

    /// The full field key, e.g. `sessions.social.strava.route`.
    public let key: String
    /// The platform: `instagram`, `website`, `strava`, …
    public let platform: String
    /// The stored, normalized value (handle / origin / path).
    public let value: String
    /// The canonical absolute URL.
    public let url: URL
    public let displayKind: DisplayKind
    /// Position among the owner's links, so two values on one key stay distinct.
    let index: Int

    public var id: String { "\(key)#\(index)" }

    /// "Instagram", "Strava Route" — the web's `defaultSocialLabel`, which
    /// the home footer uses as each icon's accessible name.
    public var label: String { SocialLinks.defaultLabel(forKey: key) }

    /// "@sessions", "example.com", or the label — the web's
    /// `socialLinkDisplayText`.
    public var displayText: String {
        switch displayKind {
        case .handle: value.hasPrefix("@") ? value : "@\(value)"
        case .domain: value
        case .label: label
        }
    }
}

/// The social-link catalog and URL derivation, ported once from the web so
/// every native surface (About, the home links grid, the staff sheet) links a
/// stored value the same way.
public enum SocialLinks {
    static let namespace = "sessions.social."

    /// Every well-known social field, in the web catalog's order, with the
    /// platform it links to.
    static let fields: [(slug: String, platform: String)] = [
        ("instagram", "instagram"), ("tiktok", "tiktok"), ("x", "x"), ("facebook", "facebook"),
        ("youtube", "youtube"), ("mastodon", "mastodon"), ("bluesky", "bluesky"), ("threads", "threads"),
        ("website", "website"),
        // Listening links — an artist's in a lineup.
        ("spotify", "spotify"), ("apple-music", "apple-music"), ("soundcloud", "soundcloud"),
        ("bandcamp", "bandcamp"), ("beatport", "beatport"), ("resident-advisor", "resident-advisor"),
        ("strava", "strava"), ("strava.club", "strava"), ("strava.route", "strava"), ("strava.segment", "strava"),
        ("strava.athlete", "strava"), ("strava.activity", "strava"),
        ("meetup", "meetup"), ("discord", "discord"), ("whatsapp", "whatsapp"),
        ("komoot", "komoot"), ("komoot.tour", "komoot"), ("alltrails", "alltrails"), ("alltrails.trail", "alltrails"),
        ("garmin", "garmin"),
    ]

    /// An owner's `metadata { name values }` as links, in catalog order, one
    /// per stored value. Non-social and empty entries are ignored.
    public static func items(from metadata: [(name: String, values: [String])]) -> [SocialLink] {
        var byKey: [String: [String]] = [:]
        for entry in metadata {
            byKey[normalizedKey(entry.name), default: []] += entry.values
        }
        var links: [SocialLink] = []
        for field in fields {
            let key = namespace + field.slug
            for raw in byKey[key] ?? [] {
                // Writes store the normalized form; normalizing again keeps rows
                // written before that (a pasted profile URL) linking right.
                let value = normalize(platform: field.platform, raw)
                guard !value.isEmpty, let url = href(platform: field.platform, value: value) else { continue }
                links.append(SocialLink(
                    key: key,
                    platform: field.platform,
                    value: value,
                    url: url,
                    displayKind: displayKind(field.platform),
                    index: links.count
                ))
            }
        }
        return links
    }

    /// The canonical absolute URL for a stored value — the web's `socialLinkHref`.
    public static func href(platform: String, value: String) -> URL? {
        let string: String
        switch platform {
        case "instagram": string = "https://instagram.com/\(value)"
        case "tiktok": string = "https://tiktok.com/@\(value)"
        case "x": string = "https://x.com/\(value)"
        case "facebook": string = "https://facebook.com/\(value)"
        case "youtube": string = "https://youtube.com/@\(value)"
        case "mastodon":
            // Stored as `user@instance.tld`; mastodon.social when unqualified.
            if let at = value.lastIndex(of: "@"), at > value.startIndex {
                string = "https://\(value[value.index(after: at)...])/@\(value[..<at])"
            } else {
                string = "https://mastodon.social/@\(value)"
            }
        case "bluesky": string = "https://bsky.app/profile/\(value)"
        case "threads": string = "https://threads.net/@\(value)"
        case "website": string = "https://\(value)"
        case "strava": string = "https://www.strava.com/\(value)"
        case "meetup": string = "https://www.meetup.com/\(value)"
        case "discord": string = "https://discord.gg/\(value)"
        case "whatsapp": string = "https://chat.whatsapp.com/\(value)"
        case "komoot": string = "https://www.komoot.com/\(value)"
        case "alltrails": string = "https://www.alltrails.com/\(value)"
        case "garmin": string = "https://connect.garmin.com/\(value)"
        case "spotify": string = "https://open.spotify.com/\(value)"
        case "apple-music": string = "https://music.apple.com/\(value)"
        case "soundcloud": string = "https://soundcloud.com/\(value)"
        // Stored as the artist's subdomain: `lunavale` → lunavale.bandcamp.com.
        case "bandcamp": string = "https://\(value).bandcamp.com"
        case "beatport": string = "https://www.beatport.com/\(value)"
        case "resident-advisor": string = "https://ra.co/\(value)"
        default: return nil
        }
        return URL(string: string)
            ?? string.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap(URL.init(string:))
    }

    static func displayKind(_ platform: String) -> SocialLink.DisplayKind {
        switch platform {
        case "instagram", "tiktok", "x", "facebook", "youtube", "mastodon", "bluesky", "threads", "soundcloud": .handle
        case "website": .domain
        default: .label
        }
    }

    /// The web's `defaultSocialLabel`: the slug after `sessions.social.`,
    /// humanized ("strava.route" → "Strava Route").
    public static func defaultLabel(forKey key: String) -> String {
        let normalized = normalizedKey(key)
        let slug = normalized.hasPrefix(namespace) ? String(normalized.dropFirst(namespace.count)) : normalized
        let special = ["x": "X", "tiktok": "TikTok", "youtube": "YouTube", "whatsapp": "WhatsApp", "alltrails": "AllTrails",
            "soundcloud": "SoundCloud", "apple-music": "Apple Music", "resident-advisor": "Resident Advisor",
        ]
        return slug.split(separator: ".").map { part in
            special[String(part)] ?? part.prefix(1).uppercased() + part.dropFirst()
        }
        .joined(separator: " ")
    }

    /// The brand glyph the web serves for a platform; `nil` for a platform
    /// with no raster glyph (website, and the SVG-only ones, which an
    /// `AsyncImage` can't draw) — show a generic glyph instead.
    /// `scale` is the display's (`@Environment(\.displayScale)`), so a 3×
    /// screen fetches a 3× bitmap.
    public static func iconURL(platform: String, origin: URL, pointSize: Int = 24, scale: Double = 2) -> URL? {
        guard let ext = rasterIconExtensions[platform] else { return nil }
        let pixels = Int((Double(pointSize) * max(scale, 1)).rounded(.up))
        return URL(string: "/assets/static/icons/social/\(platform).\(ext)?w=\(pixels)", relativeTo: origin)?
            .absoluteURL
    }

    /// The music platforms' marks ship in the package as vector assets
    /// (`BrandGlyphs.xcassets`, exported from the web's `brandGlyphs.ts`),
    /// so they draw at once and in full; `nil` for every other platform.
    public static func bundledIconName(platform: String) -> String? {
        bundledIcons.contains(platform) ? "social-\(platform)" : nil
    }

    private static let bundledIcons: Set<String> = [
        "spotify", "apple-music", "soundcloud", "bandcamp", "beatport", "resident-advisor",
        "whatsapp", "facebook", "x",
    ]

    private static let rasterIconExtensions: [String: String] = [
        "bluesky": "png", "facebook": "webp", "instagram": "png", "mastodon": "png",
        "threads": "png", "tiktok": "png", "x": "png", "youtube": "webp",
    ]

    // MARK: Normalization

    /// Platforms whose stored value is the path after the service's origin.
    private static let pathHosts: [String: [String]] = [
        "strava": ["strava.com", "www.strava.com"],
        "meetup": ["meetup.com", "www.meetup.com"],
        "discord": ["discord.gg", "discord.com", "discordapp.com", "www.discord.com"],
        "whatsapp": ["chat.whatsapp.com", "whatsapp.com"],
        "komoot": ["komoot.com", "www.komoot.com", "komoot.de"],
        "alltrails": ["alltrails.com", "www.alltrails.com"],
        "garmin": ["connect.garmin.com", "www.garmin.com", "garmin.com"],
        "spotify": ["open.spotify.com", "spotify.com", "www.spotify.com"],
        "apple-music": ["music.apple.com"],
        "beatport": ["beatport.com", "www.beatport.com"],
        "resident-advisor": ["ra.co", "www.ra.co", "residentadvisor.net"],
    ]

    /// Hosts a pasted profile URL for a handle platform can be on.
    private static let handleHosts: [String: [String]] = [
        "instagram": ["instagram.com"],
        "tiktok": ["tiktok.com"],
        "x": ["x.com", "twitter.com"],
        "facebook": ["facebook.com", "fb.com", "fb.me"],
        "youtube": ["youtube.com", "youtu.be"],
        "mastodon": ["mastodon.social"],
        "bluesky": ["bsky.app"],
        "threads": ["threads.net", "threads.com"],
        "soundcloud": ["soundcloud.com", "on.soundcloud.com"],
    ]

    /// The web's `normalizeSocialValue`: a pasted URL becomes the handle /
    /// origin / path the platform stores.
    static func normalize(platform: String, _ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let hasScheme = trimmed.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil

        if platform == "website" {
            let candidate = hasScheme ? trimmed : "https://\(trimmed)"
            guard let components = URLComponents(string: candidate), let host = components.host?.lowercased() else {
                return trimmed
            }
            return components.port.map { "\(host):\($0)" } ?? host
        }

        if platform == "bandcamp" {
            // `https://lunavale.bandcamp.com/album/x`, `lunavale.bandcamp.com` or `lunavale`.
            let host = trimmed
                .replacingOccurrences(of: "^https?://", with: "", options: [.regularExpression, .caseInsensitive])
                .split(whereSeparator: { "/?#".contains($0) }).first.map(String.init)?.lowercased() ?? ""
            if let range = host.range(of: "^[a-z0-9-]+(?=\\.bandcamp\\.com$)", options: .regularExpression) {
                return String(host[range])
            }
            return trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
        }

        if let hosts = pathHosts[platform] {
            let lower = trimmed.lowercased()
            var path = trimmed
            if hasScheme || hosts.contains(where: { lower.hasPrefix($0) }) {
                let candidate = hasScheme ? trimmed : "https://\(trimmed)"
                path = URLComponents(string: candidate)?.path ?? trimmed
            }
            path = path.replacingOccurrences(of: "^/+", with: "", options: .regularExpression)
                .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
            if platform == "discord" {
                path = path.replacingOccurrences(of: "^invite/", with: "", options: .regularExpression)
            }
            return path
        }

        let handle = handleFromProfileURL(platform: platform, trimmed, hasScheme: hasScheme) ?? trimmed
        return handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
    }

    private static func handleFromProfileURL(platform: String, _ input: String, hasScheme: Bool) -> String? {
        let bare = input
            .replacingOccurrences(of: "^https?://", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "^www\\.", with: "", options: [.regularExpression, .caseInsensitive])
            .lowercased()
        let onKnownHost = (handleHosts[platform] ?? []).contains { host in
            guard bare.hasPrefix(host) else { return false }
            let rest = bare.dropFirst(host.count)
            return rest.isEmpty || ["/", "?", "#"].contains(rest.first!)
        }
        let onMastodonInstance = platform == "mastodon"
            && bare.range(of: "^[^\\s/@]+\\.[^\\s/@]+/@", options: .regularExpression) != nil
        guard hasScheme || onKnownHost || onMastodonInstance,
              let components = URLComponents(string: hasScheme ? input : "https://\(input)")
        else { return nil }

        let segments = components.path.split(separator: "/").map { segment in
            String(segment).removingPercentEncoding ?? String(segment)
        }
        let first = segments.first ?? ""
        switch platform {
        case "facebook":
            // A numeric profile has no vanity handle: keep its id query.
            if first == "profile.php", let id = components.queryItems?.first(where: { $0.name == "id" })?.value {
                return "profile.php?id=\(id)"
            }
            return first
        case "bluesky":
            return first == "profile" ? (segments.count > 1 ? segments[1] : "") : first
        case "mastodon":
            guard first.hasPrefix("@") else { return first }
            let user = String(first.dropFirst())
            let host = (components.host ?? "").lowercased()
                .replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
            return user.contains("@") ? user : "\(user)@\(host)"
        default:
            return first
        }
    }

    /// The web's `normalizeMetadataKey`, for the shapes social keys come in.
    static func normalizedKey(_ name: String) -> String {
        var key = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.hasPrefix("$.") { key = "sessions." + key.dropFirst(2) }
        return key.lowercased()
            .replacingOccurrences(of: "\\s+", with: ".", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9.-]+", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "[.-]*\\.[.-]*", with: ".", options: .regularExpression)
            .replacingOccurrences(of: "-{2,}", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "^[.-]+|[.-]+$", with: "", options: .regularExpression)
    }
}
