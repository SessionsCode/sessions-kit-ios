import SwiftUI
import SessionsDesignSystem

/// What a video link can show of itself before anyone opens it: the web's
/// `readVideoLink`, on the same table of URLs. A still when the host has a
/// predictable one (YouTube), and the host's name to say where it goes.
public struct VideoLink: Sendable, Hashable {
    public let url: URL
    /// "YouTube", or the link's bare host ("vimeo.com").
    public let source: String
    /// A 16:9-croppable still; nil when the host offers no predictable one.
    public let thumbnailURL: URL?

    /// Nil for anything but an http(s) link, so a stored `javascript:` is never opened.
    public init?(string: String) {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = Self.bareHost(of: url) else { return nil }
        self.url = url
        if let id = Self.youTubeVideoID(in: string) {
            source = "YouTube"
            // `hqdefault` exists for every video; a 16:9 fill crops its bars.
            thumbnailURL = URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
        } else {
            source = host
            thumbnailURL = nil
        }
    }

    /// The `sessions.trailer` link among metadata entries, if it is a usable one.
    public static func trailer(in entries: [(name: String, values: [String])]) -> VideoLink? {
        entries.first { $0.name == "sessions.trailer" }?.values.first.flatMap(VideoLink.init(string:))
    }

    static func youTubeVideoID(in string: String) -> String? {
        guard let url = URL(string: string),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = bareHost(of: url) else { return nil }
        let segments = url.pathComponents.filter { $0 != "/" }
        let id: String?
        if host == "youtu.be" {
            id = segments.first
        } else if ["youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com"].contains(host) {
            if segments.first == "watch" {
                id = components.queryItems?.first { $0.name == "v" }?.value
            } else if let first = segments.first, ["embed", "shorts", "live", "v"].contains(first), segments.count > 1 {
                id = segments[1]
            } else {
                id = nil
            }
        } else {
            id = nil
        }
        guard let id, id.count == 11,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else { return nil }
        return id
    }

    private static func bareHost(of url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A show's trailer: a 16:9 still with a play mark, "Watch the trailer" and
/// where it plays — the web's `TrailerTile`. The whole tile opens the video's
/// own page, or its app. Any other host, or a still that fails to load, falls
/// back to the show's poster, softened, and to the plain tile with no poster.
public struct TrailerTile: View {
    let link: VideoLink
    let posterURL: URL?

    @Environment(\.brandTheme) private var brand
    @Environment(\.openURL) private var openURL

    public init(link: VideoLink, posterURL: URL? = nil) {
        self.link = link
        self.posterURL = posterURL
    }

    public var body: some View {
        Button {
            openURL(link.url)
        } label: {
            Color(white: 0.07)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay { backdrop }
                .overlay {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.1), .black.opacity(0.7)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 20))
                        .frame(width: 56, height: 56)
                        .background(.black.opacity(0.6), in: Circle())
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.sm) {
                        Text(L10n.string("showtimes.watchTrailer"))
                            .font(SessionsTypography.rowTitleStrong)
                        Spacer(minLength: 0)
                        Text(verbatim: link.source)
                            .font(SessionsTypography.caption)
                            .opacity(0.8)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, SessionsSpacing.md)
                    .padding(.bottom, SessionsSpacing.sm)
                }
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.string("showtimes.watchTrailer")), \(link.source)"))
        .accessibilityAddTraits(.isLink)
    }

    @ViewBuilder
    private var backdrop: some View {
        if let still = link.thumbnailURL {
            AsyncImage(url: still) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else if phase.error != nil {
                    posterBackdrop
                }
            }
        } else {
            posterBackdrop
        }
    }

    @ViewBuilder
    private var posterBackdrop: some View {
        if let posterURL {
            AsyncImage(url: posterURL) { image in
                image.resizable().scaledToFill().blur(radius: 6).brightness(-0.25)
            } placeholder: {
                Color.clear
            }
        }
    }
}
