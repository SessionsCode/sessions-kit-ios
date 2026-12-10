#if canImport(UIKit)
import SwiftDraw
import SwiftUI
import UIKit

/// What ``RemoteImage`` has for its URL so far.
enum RemoteImagePhase {
    case empty
    case success(Image)
    case failure
}

/// `AsyncImage`, but it also draws SVG. Business logos are often SVG marks —
/// the web shows them with a plain `<img>` — and `AsyncImage` only decodes
/// raster formats, so those businesses fell back to their initials. Raster
/// bytes decode as before; bytes `UIImage` can't read that are SVG are
/// rendered with SwiftDraw at the size they're shown, so they stay sharp.
/// Decoded images are kept in memory, so a list scrolling back doesn't flash
/// its placeholders.
struct RemoteImage<Content: View>: View {
    private let url: URL
    private let pointSize: CGFloat
    private let content: (RemoteImagePhase) -> Content
    /// Draws any size already decoded for the URL at once (a list row's
    /// copy), for a placeholder layer under a bigger rendition.
    private let anySize: Bool

    @Environment(\.displayScale) private var displayScale
    @State private var result: (key: String, image: UIImage?)?

    /// - Parameter pointSize: The square the image fills, in points; an SVG
    ///   is drawn to cover it.
    init(url: URL, pointSize: CGFloat, anySize: Bool = false, @ViewBuilder content: @escaping (RemoteImagePhase) -> Content) {
        self.url = url
        self.pointSize = pointSize
        self.anySize = anySize
        self.content = content
    }

    var body: some View {
        content(phase).task(id: key) {
            guard RemoteImageCache.image(for: key) == nil else { return }
            if anySize, RemoteImageCache.image(for: anyKey) != nil { return }
            let image = await RemoteImageLoader.load(url, pixelSize: pointSize * displayScale, scale: displayScale)
            guard !Task.isCancelled else { return }
            if let image {
                RemoteImageCache.store(image, for: key)
                RemoteImageCache.store(image, for: anyKey)
            }
            // The photo eases in over its placeholder rather than popping.
            withAnimation(.easeOut(duration: 0.2)) { result = (key, image) }
        }
    }

    private var key: String { "\(url.absoluteString)@\(Int((pointSize * displayScale).rounded()))" }

    /// The last rendition decoded for the URL, whatever its size.
    private var anyKey: String { "\(url.absoluteString)@any" }

    private var phase: RemoteImagePhase {
        if let cached = RemoteImageCache.image(for: key) { return .success(Image(uiImage: cached)) }
        if anySize, let cached = RemoteImageCache.image(for: anyKey) { return .success(Image(uiImage: cached)) }
        // A file an app kept (the signed-in person's photo) draws on the
        // first frame, not a placeholder first.
        if url.isFileURL, let image = UIImage(contentsOfFile: url.path) {
            RemoteImageCache.store(image, for: key)
            return .success(Image(uiImage: image))
        }
        guard let result, result.key == key else { return .empty }
        return result.image.map { .success(Image(uiImage: $0)) } ?? .failure
    }
}

private enum RemoteImageCache {
    nonisolated(unsafe) private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    static func image(for key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    static func store(_ image: UIImage, for key: String) { cache.setObject(image, forKey: key as NSString) }
}

enum RemoteImageLoader {
    /// Fetches through the shared session (and its URL cache), then decodes
    /// off the main actor.
    static func load(_ url: URL, pixelSize: CGFloat, scale: CGFloat) async -> UIImage? {
        guard let (data, response) = try? await URLSession.shared.data(from: url) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        let mimeType = response.mimeType
        return await Task.detached(priority: .userInitiated) {
            decode(data, mimeType: mimeType, pixelSize: pixelSize, scale: scale)
        }.value
    }

    /// Raster first; then SVG, scaled uniformly to cover a `pixelSize`
    /// square (the view crops it the way `scaledToFill` crops a photo).
    static func decode(_ data: Data, mimeType: String?, pixelSize: CGFloat, scale: CGFloat) -> UIImage? {
        if mimeType?.contains("svg") != true, let image = UIImage(data: data) { return image }
        guard isSVG(data, mimeType: mimeType), let svg = SVG(data: data),
              svg.size.width > 0, svg.size.height > 0
        else { return nil }
        let points = pixelSize / max(scale, 1)
        let factor = max(points / svg.size.width, points / svg.size.height)
        return svg.scaled(factor).rasterize(scale: max(scale, 1))
    }

    /// An `image/svg+xml` response, or bytes whose start names an `<svg`
    /// root (after an XML declaration, comments or a doctype).
    static func isSVG(_ data: Data, mimeType: String?) -> Bool {
        if mimeType?.contains("svg") == true { return true }
        guard let head = String(data: data.prefix(1024), encoding: .utf8) else { return false }
        return head.range(of: "<svg", options: .caseInsensitive) != nil
    }
}
#endif
