import SwiftUI
import AVKit
import SessionsDesignSystem
#if canImport(WebKit) && canImport(UIKit)
import WebKit
#endif

/// A standalone clip: an uploaded video in the system player (poster first,
/// loaded on tap so a page of blocks doesn't buffer video it may never play),
/// or a YouTube / Vimeo `embedUrl` in an inline web player — the same
/// privacy-friendly player host the web page frames.
struct VideoBlockView: View {
    let config: VideoBlockConfig
    let context: HomeContext
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: VideoBlockConfig?) -> Bool {
        config?.video != nil || config?.embedUrl.nonBlank != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let title = config.title.nonBlank {
                HomeBlockHeading(title: title)
            }
            Group {
                if let video = config.video, let url = HomeAssetURL.resolve(video.url, base: context.assetBaseURL) {
                    UploadedVideoPlayer(url: url, poster: video.poster, context: context)
                        .aspectRatio(video.aspectRatio ?? 16.0 / 9.0, contentMode: .fit)
                } else if let embed = config.embedUrl.nonBlank, let url = URL(string: embed) {
                    EmbeddedVideoPlayer(
                        url: url,
                        title: config.title.nonBlank ?? L10n.string("video.playerTitle"),
                        origin: context.assetBaseURL
                    )
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                }
            }
            .frame(maxWidth: .infinity)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
            if let caption = config.caption.nonBlank {
                Text(caption)
                    .font(SessionsTypography.caption)
                    .foregroundStyle(Color.sessionsSubduedText)
            }
        }
        .padding(.horizontal, SessionsSpacing.lg)
    }
}

/// The poster with a play button until tapped, then `VideoPlayer`.
private struct UploadedVideoPlayer: View {
    let url: URL
    let poster: HomeBlockImage?
    let context: HomeContext
    @State private var player: AVPlayer?

    var body: some View {
        if let player {
            VideoPlayer(player: player)
        } else {
            Button {
                let player = AVPlayer(url: url)
                self.player = player
                player.play()
            } label: {
                ZStack {
                    if let poster {
                        RemoteImage(path: poster.url, base: context.assetBaseURL, thumbHash: poster.thumbhash)
                    } else {
                        Color.black
                    }
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 56))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(L10n.string("video.play")))
        }
    }
}

/// An inline YouTube / Vimeo player. The embed is framed from an HTML page
/// whose base URL is the business's web origin, so the player sees the same
/// referrer it gets on the web page (YouTube refuses an embed without one).
/// A spinner sits on the black until the player has loaded. It asks to play
/// inline (`playsinline=1`) but not to autoplay: unlike Android there's no
/// play card in front of it, so the player's own play button is the tap.
private struct EmbeddedVideoPlayer: View {
    let url: URL
    let title: String
    let origin: URL
    @State private var loaded = false

    var body: some View {
        #if canImport(WebKit) && canImport(UIKit)
        ZStack {
            EmbedWebView(html: html, baseURL: origin, loaded: $loaded)
                .accessibilityLabel(Text(title))
            if !loaded {
                ProgressView()
                    .tint(.white)
                    .accessibilityHidden(true)
            }
        }
        #else
        EmptyView()
        #endif
    }

    private var html: String {
        let src = Self.withQuery(url, ["playsinline": "1"]).absoluteString
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">\
        <style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style>\
        </head><body><iframe src="\(src)" allow="autoplay; fullscreen; picture-in-picture; encrypted-media" \
        allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
    }

    /// `url` with `items` set in its query, keeping what's already there.
    static func withQuery(_ url: URL, _ items: [String: String]) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var query = components.queryItems ?? []
        for (name, value) in items.sorted(by: { $0.key < $1.key }) where !query.contains(where: { $0.name == name }) {
            query.append(URLQueryItem(name: name, value: value))
        }
        components.queryItems = query
        return components.url ?? url
    }
}

#if canImport(WebKit) && canImport(UIKit)
private struct EmbedWebView: UIViewRepresentable {
    let html: String
    let baseURL: URL
    @Binding var loaded: Bool

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    /// Flips `loaded` once the framing page — and so its iframe — finishes, or fails.
    final class Coordinator: NSObject, WKNavigationDelegate {
        let loaded: Binding<Bool>
        init(loaded: Binding<Bool>) { self.loaded = loaded }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded.wrappedValue = true }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { loaded.wrappedValue = true }
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(html, baseURL: baseURL)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
