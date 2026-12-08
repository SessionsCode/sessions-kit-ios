import SwiftUI
import SessionsDesignSystem

// MARK: - Asset URL resolution

enum HomeAssetURL {
    /// Resolves a possibly root-relative asset path (`/assets/…`) to an
    /// absolute URL against `base`. Absolute inputs (with a scheme) pass
    /// through unchanged. Returns nil for empty/invalid input.
    static func resolve(_ raw: String?, base: URL) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        if let url = URL(string: raw), url.scheme != nil { return url }
        return URL(string: raw, relativeTo: base)?.absoluteURL
    }
}

// MARK: - RemoteImage

/// A remote image with a ThumbHash placeholder that resolves root-relative
/// paths against the brand's asset base. The shared building block for hero
/// backdrops, carousel covers, media tiles, and link icons.
public struct RemoteImage: View {
    @Environment(\.brandTheme) private var brand
    private let url: URL?
    private let thumbHash: String?
    private let contentMode: ContentMode

    public init(url: URL?, thumbHash: String? = nil, contentMode: ContentMode = .fill) {
        self.url = url
        self.thumbHash = thumbHash
        self.contentMode = contentMode
    }

    /// Convenience: resolve a raw (possibly relative) path against `base`.
    public init(
        path: String?,
        base: URL,
        thumbHash: String? = nil,
        contentMode: ContentMode = .fill
    ) {
        self.url = HomeAssetURL.resolve(path, base: base)
        self.thumbHash = thumbHash
        self.contentMode = contentMode
    }

    public var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().aspectRatio(contentMode: contentMode)
                    case .empty:
                        placeholder
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if let color = ThumbHash.averageColor(fromBase64: thumbHash) {
            color
        } else {
            brand.placeholderFill
        }
    }
}

// MARK: - Social platforms

public enum HomeSocialPlatform {
    /// Best-effort SF Symbol for a `sessions.social.*` platform key. Instagram,
    /// TikTok, etc. have no first-party SF Symbols, so we fall back to a generic
    /// link glyph — matching the web page's auto-derived-icon intent.
    public static func symbol(for platform: String) -> String {
        switch platform.lowercased() {
        case "email", "mail": return "envelope.fill"
        case "phone", "tel": return "phone.fill"
        case "website", "web", "link": return "globe"
        default: return "link"
        }
    }
}

// MARK: - Hero text theme resolution

extension HeroBlockConfig {
    /// Resolves `auto` to light/dark from the backdrop's sampled brightness,
    /// mirroring the web `resolveHeroTextTheme` (brightness > 0.6 → dark).
    /// Falls back to light when brightness is unknown (gradient / unsampled
    /// image, e.g. local dev without CF Image Resizing).
    var resolvedTextIsDark: Bool {
        switch textTheme {
        case .dark:
            return true
        case .light, .unknown:
            return false
        case .auto:
            let brightness: Double?
            switch background.kind {
            case .image:
                brightness = background.image?.brightness
            case .video:
                brightness = background.video?.poster?.brightness
            case .gradient, .unknown:
                brightness = nil
            }
            guard let brightness else { return false }
            return brightness > 0.6
        }
    }

    /// The text backdrop to paint, applying the same rule as the web renderer:
    /// media backdrops default to `.wash` (a band scrim alone can't carry
    /// legibility over a busy photo), the brand gradient to `.none` (it paints
    /// its own readable overlay). An unrecognized value from a newer server
    /// degrades to the default rather than to nothing.
    var resolvedTextBackdrop: TextBackdrop {
        let hasMedia = background.kind == .image || background.kind == .video
        guard hasMedia else { return .none }
        guard let textBackdrop else { return .wash }
        switch textBackdrop {
        case .none: return .none
        case .panel: return .panel
        case .wash, .unknown: return .wash
        }
    }
}
