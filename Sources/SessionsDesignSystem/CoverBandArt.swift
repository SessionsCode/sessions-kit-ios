import SwiftUI

/// What a page's photo band and its mark show, shared by the session page
/// (and its See more sheet) and the production page (and its details
/// sheet). A photo fills the band. A show's one-sheet stands whole as the
/// band's mark, at its foot above the heading where a class has its
/// business's avatar (``CoverBandPosterMark``), since upright key art cropped
/// into a wide band is the mistake this vertical's artwork handling exists to
/// avoid; behind it the band shows the production photo, or else the poster
/// itself, blurred. The web's `CoverArt`
/// (`packages/ui-compositions/session-sheet/sheet/CoverArt.tsx`).
public enum CoverBandArt: Sendable, Hashable {
    /// A landscape photo, cropped to fill the band.
    case photo(BookingRowCard.Cover)
    /// Key art, the band's mark; the band shows `backdrop` (the production
    /// photo) sharp, or the key art blurred when there is none. `aspect` is
    /// the art's own width / height; nil for a one-sheet's 2:3.
    case poster(BookingRowCard.Cover, backdrop: BookingRowCard.Cover?, aspect: CGFloat? = nil)

    /// A show's band from its key art and its production photo: the key art
    /// as the mark over the photo (or over itself, blurred), else the photo
    /// alone, else nothing.
    public static func resolve(keyArt: BookingRowCard.Cover?, keyArtAspect: CGFloat? = nil, photo: BookingRowCard.Cover?) -> CoverBandArt? {
        if let keyArt { return .poster(keyArt, backdrop: photo, aspect: keyArtAspect) }
        return photo.map(CoverBandArt.photo)
    }

    /// The key art the band's mark shows in place of the business's
    /// avatar; nil for a photo, which keeps the avatar.
    public var posterMark: BookingRowCard.Cover? {
        if case .poster(let poster, _, _) = self { return poster }
        return nil
    }
}

/// ``CoverBandArt``'s band filling whatever frame it's given (the band sizes
/// it; clip it to the band's shape): the photo, sharp; a show without one, its
/// poster blurred past the band's edges and dimmed, so the sharp copy in the
/// mark reads as the subject. Sized by the band, never by the image: a filled
/// image reports its own shape, which would grow the band.
public struct CoverBandArtView: View {
    private let art: CoverBandArt
    private let pointSize: CGFloat
    private let placeholder: BookingRowCard.Cover?

    /// `pointSize`: the band's larger side, for the photo's bitmap.
    /// `placeholder`: a smaller copy of a photo already on screen (the row
    /// the page opened from), drawn under it until it loads.
    public init(_ art: CoverBandArt, pointSize: CGFloat = 480, placeholder: BookingRowCard.Cover? = nil) {
        self.art = art
        self.pointSize = pointSize
        self.placeholder = placeholder
    }

    public var body: some View {
        switch art {
        case .photo(let photo):
            held(SessionCoverArt(photo, pointSize: pointSize, placeholder: placeholder))
        case .poster(_, let backdrop?, _):
            held(SessionCoverArt(backdrop, pointSize: pointSize, placeholder: placeholder))
        case .poster(let poster, nil, _):
            blurred(poster)
        }
    }

    /// A filled photo held to exactly the frame it's given: one of another
    /// shape than the band would otherwise report its own size, the band's
    /// clip would follow it, and the photo would run past the band's foot —
    /// under the heading, and below the line the mark hangs from.
    private func held(_ photo: some View) -> some View {
        GeometryReader { proxy in
            photo
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
    }

    private func blurred(_ poster: BookingRowCard.Cover) -> some View {
        GeometryReader { proxy in
            // Blurred and dimmed past any detail: a small copy is enough.
            SessionCoverArt(poster, pointSize: 240)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .scaleEffect(1.15)
                .blur(radius: 24, opaque: true)
                .saturation(1.15)
                .overlay(Color.black.opacity(0.3))
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// A show's one-sheet as its band's mark, where a class has its business's
/// avatar: upright 2:3 and square-cornered (a printed rectangle, whatever the
/// brand's radius), in the avatar's surface-coloured ring and shadow. The web's
/// `CoverArtPosterMark`.
public struct CoverBandPosterMark: View {
    public static let width: CGFloat = 72
    public static let height: CGFloat = 108
    /// The ring around it, as around the avatar.
    public static let ring: CGFloat = 3

    private let poster: BookingRowCard.Cover
    @Environment(\.brandTheme) private var brand

    public init(_ poster: BookingRowCard.Cover) {
        self.poster = poster
    }

    public var body: some View {
        SessionCoverArt(poster, pointSize: Self.height)
            .frame(width: Self.width, height: Self.height)
            .clipped()
            .padding(Self.ring)
            .background(brand.surfaceSecondaryBackground)
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .accessibilityHidden(true)
    }
}
