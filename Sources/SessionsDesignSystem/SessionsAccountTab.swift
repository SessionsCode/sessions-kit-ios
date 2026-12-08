#if canImport(UIKit)
import SwiftUI
import UIKit

// Every Sessions app ends its tab bar on Account — the person's own space,
// with Settings inside it — and once someone is signed in the tab wears their
// photo, as Apple's own apps do. A tab bar only takes a still image, so the
// photo is fetched and cut round ahead of time by ``SessionsAccountTabPhoto``,
// owned beside the `TabView`, and the tab's label draws it with
// ``SessionsAccountTabIcon``.

/// The signed-in person's photo, round and tab-bar sized, for the Account
/// tab. Feed it the account card's state with
/// `.sessionsAccountTabPhoto(_:state:)` on the `TabView`.
@MainActor
@Observable
public final class SessionsAccountTabPhoto {
    /// Their photo, cut round; nil signed out, while it loads, or when they
    /// have none (the tab keeps the person symbol).
    public private(set) var image: UIImage?
    /// The size the tab bar draws its icons at.
    static let pointSize: CGFloat = 26

    /// The photo and appearance the image was drawn from, once it was.
    private var drawn: (url: URL, dark: Bool)?

    public init() {}

    func update(_ state: SessionsAccountCardState, scale: CGFloat, dark: Bool) async {
        guard case .signedIn(let person) = state, let url = person.photoURL else {
            drawn = nil
            image = nil
            return
        }
        // Only a photo that was drawn counts as done: a load a state change
        // cancelled, or one that failed, is tried again next time.
        if let drawn, drawn.url == url, drawn.dark == dark { return }
        let size = Self.pointSize
        let photo: UIImage? = if url.isFileURL {
            UIImage(contentsOfFile: url.path)
        } else {
            await RemoteImageLoader.load(url, pixelSize: size * scale, scale: scale)
        }
        guard !Task.isCancelled, let photo else { return }
        image = Self.round(photo, size: size, scale: scale, dark: dark)
        drawn = (url, dark)
    }

    /// The photo filled into a circle at `size`, with a hairline round its
    /// edge so a pale photo still reads as a disc on the bar.
    static func round(_ photo: UIImage, size: CGFloat, scale: CGFloat, dark: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIBezierPath(ovalIn: bounds).addClip()
            let aspect = max(size / photo.size.width, size / photo.size.height)
            let drawn = CGSize(width: photo.size.width * aspect, height: photo.size.height * aspect)
            photo.draw(in: CGRect(
                x: (size - drawn.width) / 2, y: (size - drawn.height) / 2,
                width: drawn.width, height: drawn.height))
            // The bar's own ink, for the appearance it is drawn in.
            UIColor.label
                .resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
                .withAlphaComponent(dark ? 0.24 : 0.12)
                .setStroke()
            let ring = UIBezierPath(ovalIn: bounds.insetBy(dx: 0.25, dy: 0.25))
            ring.lineWidth = 0.5
            ring.stroke()
            _ = context
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// The Account tab's icon: their photo once signed in, the person symbol
/// otherwise.
public struct SessionsAccountTabIcon: View {
    private let photo: SessionsAccountTabPhoto

    public init(_ photo: SessionsAccountTabPhoto) {
        self.photo = photo
    }

    public var body: some View {
        if let image = photo.image {
            Image(uiImage: image).renderingMode(.original)
        } else {
            Image(systemName: "person.crop.circle")
        }
    }
}

public extension View {
    /// Keeps the Account tab's photo in step with who is signed in.
    func sessionsAccountTabPhoto(_ photo: SessionsAccountTabPhoto, state: SessionsAccountCardState) -> some View {
        modifier(SessionsAccountTabPhotoLoader(photo: photo, state: state))
    }
}

private struct SessionsAccountTabPhotoLoader: ViewModifier {
    let photo: SessionsAccountTabPhoto
    let state: SessionsAccountCardState
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme

    private struct Key: Equatable {
        let state: SessionsAccountCardState
        let dark: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Key(state: state, dark: colorScheme == .dark)) {
            await photo.update(state, scale: displayScale, dark: colorScheme == .dark)
        }
    }
}
#endif
