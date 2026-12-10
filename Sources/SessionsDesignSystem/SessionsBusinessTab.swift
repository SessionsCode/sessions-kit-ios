#if canImport(UIKit)
import SwiftUI
import UIKit

// A white-label app's Home tab wears the business's own mark, as its Account
// tab wears the person's photo (`SessionsAccountTab`): the app is the
// business's, so its home is too. A tab bar only takes a still image, so the
// mark is fetched and cut to the brand's rounded square ahead of time by
// ``SessionsBusinessTabMark``, owned beside the `TabView`, and the tab's
// label draws it with ``SessionsBusinessTabIcon``.

/// The business's mark, tab-bar sized, for the Home tab. Feed it the
/// business's icon with `.sessionsBusinessTabMark(_:iconURL:)` on the
/// `TabView`.
@MainActor
@Observable
public final class SessionsBusinessTabMark {
    /// The mark, cut to the brand's rounded square; nil while it loads, or
    /// when the business has none (the tab keeps its symbol).
    public private(set) var image: UIImage?
    /// The size the tab bar draws its icons at.
    static let pointSize: CGFloat = 26

    /// The mark and appearance the image was drawn from, once it was.
    private var drawn: (url: URL, dark: Bool, radius: CGFloat)?

    public init() {}

    func update(_ url: URL?, radius: CGFloat, scale: CGFloat, dark: Bool) async {
        guard let url else {
            drawn = nil
            image = nil
            return
        }
        // Only a mark that was drawn counts as done: a load a change
        // cancelled, or one that failed, is tried again next time.
        if let drawn, drawn.url == url, drawn.dark == dark, drawn.radius == radius { return }
        // Another business's mark never stays on the tab while this one loads.
        if drawn?.url != url { image = nil }
        let size = Self.pointSize
        let mark: UIImage? = if url.isFileURL {
            UIImage(contentsOfFile: url.path)
        } else {
            await RemoteImageLoader.load(url, pixelSize: size * scale, scale: scale)
        }
        guard !Task.isCancelled, let mark else { return }
        image = Self.cut(mark, size: size, radius: radius, scale: scale, dark: dark)
        drawn = (url, dark, radius)
    }

    /// The mark filled into a rounded square at `size`, with a hairline
    /// round its edge so a pale mark still reads as a tile on the bar.
    static func cut(_ mark: UIImage, size: CGFloat, radius: CGFloat, scale: CGFloat, dark: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            UIBezierPath(roundedRect: bounds, cornerRadius: radius).addClip()
            let aspect = max(size / mark.size.width, size / mark.size.height)
            let drawn = CGSize(width: mark.size.width * aspect, height: mark.size.height * aspect)
            mark.draw(in: CGRect(
                x: (size - drawn.width) / 2, y: (size - drawn.height) / 2,
                width: drawn.width, height: drawn.height))
            // The bar's own ink, for the appearance it is drawn in.
            UIColor.label
                .resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
                .withAlphaComponent(dark ? 0.24 : 0.12)
                .setStroke()
            let ring = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), cornerRadius: radius)
            ring.lineWidth = 0.5
            ring.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// The Home tab's icon: the business's mark once it has loaded, `fallback`
/// (a house) otherwise.
public struct SessionsBusinessTabIcon: View {
    private let mark: SessionsBusinessTabMark
    private let fallback: String

    public init(_ mark: SessionsBusinessTabMark, fallbackSystemImage fallback: String = "house") {
        self.mark = mark
        self.fallback = fallback
    }

    public var body: some View {
        if let image = mark.image {
            Image(uiImage: image).renderingMode(.original)
        } else {
            Image(systemName: fallback)
        }
    }
}

public extension View {
    /// Keeps the Home tab's mark in step with the business's icon. The
    /// mark resolves a host-relative icon against `sessionsAssetOrigin`,
    /// as ``Avatar`` does.
    func sessionsBusinessTabMark(_ mark: SessionsBusinessTabMark, iconURL: URL?) -> some View {
        modifier(SessionsBusinessTabMarkLoader(mark: mark, iconURL: iconURL))
    }
}

private struct SessionsBusinessTabMarkLoader: ViewModifier {
    let mark: SessionsBusinessTabMark
    let iconURL: URL?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAssetOrigin) private var assetOrigin

    private struct Key: Equatable {
        let url: URL?
        let dark: Bool
        let radius: CGFloat
    }

    func body(content: Content) -> some View {
        let url = iconURL?.resolvingAsset(against: assetOrigin)
        // The same corner the mark wears everywhere else at this size.
        let radius = Avatar.roundedCornerRadius(size: SessionsBusinessTabMark.pointSize, radii: brand.radii)
        content.task(id: Key(url: url, dark: colorScheme == .dark, radius: radius)) {
            await mark.update(url, radius: radius, scale: displayScale, dark: colorScheme == .dark)
        }
    }
}
#endif
