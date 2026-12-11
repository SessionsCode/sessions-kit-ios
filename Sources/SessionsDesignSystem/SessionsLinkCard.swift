#if canImport(UIKit)
import SwiftUI
import UIKit

/// A session's link-preview card, drawn live: the card a messaging app
/// unfurls for the session's link, laid out exactly as the og-image worker
/// lays it out (the web's `renderSessionCard` in
/// `packages/core/link-preview-card.ts`), so the Share sheet's bubble shows
/// the card the message will carry rather than a stand-in for it.
///
/// It is laid out in the card's own 1200×630 space and scaled to the width
/// it is given. Its words and layout draw at once; its pictures (the logo,
/// the artwork, the staff photos) come in together once they have all
/// loaded, or after ``maxPictureWait`` on a slow first visit. Call
/// ``prefetch(_:)`` when the page that shares the session loads, so the card
/// is whole the moment the sheet opens. Hidden from VoiceOver: the bubble's
/// caption names the link.
public struct SessionsLinkCard: View {
    let content: SessionsLinkCardContent

    @Environment(\.brandTheme) private var brand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pictures: [URL: UIImage]
    @State private var failed: Set<URL> = []
    @State private var revealed: Bool

    public init(content: SessionsLinkCardContent) {
        self.content = content
        let cached = SessionsLinkCardPictures.cached(content.imageURLs)
        _pictures = State(initialValue: cached)
        _revealed = State(initialValue: content.imageURLs.allSatisfy { cached[$0] != nil })
    }

    /// The longest the card holds its pictures back: warmed, they are
    /// already decoded; on a slow first visit each shows as it arrives.
    public static let maxPictureWait: Duration = .milliseconds(300)

    /// Fetches and decodes `content`'s pictures ahead of time, so a card
    /// drawn later paints them in its first frame.
    public static func prefetch(_ content: SessionsLinkCardContent) {
        SessionsLinkCardPictures.prefetch(content.imageURLs)
    }

    public var body: some View {
        GeometryReader { proxy in
            card
                .frame(width: Layout.width, height: Layout.height)
                .scaleEffect(proxy.size.width / Layout.width, anchor: .topLeading)
        }
        .aspectRatio(Layout.width / Layout.height, contentMode: .fit)
        .background(surface)
        .clipped()
        .accessibilityHidden(true)
        .task(id: content.imageURLs) { await loadPictures() }
    }

    private typealias Layout = SessionsLinkCardLayout

    private var metrics: Layout.Metrics { Layout.metrics(content) }

    // MARK: Colours

    /// The business's own brand tokens over the theme the card is drawn in,
    /// so a token the business left unset falls back to the app's brand.
    private var theme: BrandTheme {
        content.theming.isEmpty ? brand : brand.overriding(content.theming)
    }

    /// Over artwork the brand's surface no longer applies (the backdrop is
    /// the picture), so the card's text turns white on a near-black surface,
    /// as the web restates its two surface tokens over a cover.
    private var hasArt: Bool { content.art != nil }

    private var text: Color {
        hasArt ? Self.overArtText : theme.surfacePrimaryText
    }

    private var surface: Color {
        hasArt ? Self.overArtSurface : theme.surfacePrimaryBackground
    }

    private var accent: Color { theme.accentColor }

    /// The initials on the logo and avatar fallbacks, on the brand gradient
    /// (`--sessions-color-accent-on`).
    private var initialInk: Color { theme.accentOnColor }

    /// The "+N" disc: the brand's secondary surface and its text.
    private var moreFill: Color { theme.surfaceSecondaryBackground }
    private var moreInk: Color {
        Color(hex: theme.value("--sessions-color-surface-secondary-text")) ?? theme.surfacePrimaryText
    }

    /// The logo's corners: `--sessions-card-border-radius`, else 16.
    private var logoRadius: CGFloat {
        BrandRadii.pixels(theme.value("--sessions-card-border-radius")) ?? 16
    }

    /// The headline's weight: `--sessions-heading-weight`, else bold.
    private var headingWeight: Font.Weight {
        switch BrandTheme.leadingNumber(theme.value("--sessions-heading-weight")) ?? 700 {
        case ..<150: .ultraLight
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    /// The brand gradient as CSS composes it: from, the sRGB midpoint at
    /// `balance%`, to; a lone `from` paints solid.
    private var gradientStops: [Gradient.Stop] {
        guard let from = theme.brandGradientFromHex, let fromColor = Color(hex: from) else {
            return [.init(color: accent, location: 0), .init(color: accent, location: 1)]
        }
        guard let to = theme.brandGradientToHex, let toColor = Color(hex: to) else {
            return [.init(color: fromColor, location: 0), .init(color: fromColor, location: 1)]
        }
        let balance = min(max(theme.brandGradientBalance ?? 50, 0), 100) / 100
        return [
            .init(color: fromColor, location: 0),
            .init(color: Self.midpoint(from, to) ?? fromColor, location: balance),
            .init(color: toColor, location: 1),
        ]
    }

    private var gradientAngle: Double {
        theme.brandGradientAngle ?? 135
    }

    private func brandGradient(width: Double, height: Double) -> LinearGradient {
        let (start, end) = Self.cssGradientPoints(angle: gradientAngle, width: width, height: height)
        return LinearGradient(stops: gradientStops, startPoint: start, endPoint: end)
    }

    // MARK: The card

    private var card: some View {
        let metrics = metrics
        return ZStack(alignment: .topLeading) {
            backdrop
            artwork(metrics)
            accentBar
            VStack(alignment: .leading, spacing: 0) {
                header(metrics)
                lede(metrics)
                bottom(metrics)
            }
            .padding(.top, Layout.padding)
            .padding(.leading, Layout.padding)
            .padding(.bottom, Layout.padding)
            .padding(.trailing, metrics.posterWidth.map { Layout.padding + Double($0) + Layout.posterGap } ?? Layout.padding)
            .frame(width: Layout.width, height: Layout.height, alignment: .topLeading)
        }
        .frame(width: Layout.width, height: Layout.height)
        .clipped()
        .foregroundStyle(text)
    }

    /// The brand surface under an accent wash from the top-trailing corner
    /// (`radial-gradient(120% 140% at 100% 0%, accent 22%, transparent 60%)`).
    private var backdrop: some View {
        surface
            .overlay(alignment: .topLeading) {
                EllipticalGradient(
                    stops: [
                        .init(color: accent.opacity(0.22), location: 0),
                        .init(color: accent.opacity(0), location: 0.6),
                    ],
                    center: .center
                )
                .frame(width: Layout.width * 1.2 * 2, height: Layout.height * 1.4 * 2)
                .position(x: Layout.width, y: 0)
            }
            .frame(width: Layout.width, height: Layout.height)
            .clipped()
    }

    @ViewBuilder
    private func artwork(_ metrics: Layout.Metrics) -> some View {
        switch content.art {
        case .cover(let url):
            picture(url)
                .frame(width: Layout.width, height: Layout.height)
                .clipped()
            scrim
        case .poster(let url, _, _):
            // The wash is the poster itself, blurred and over-scaled: the card
            // takes the art's own palette without cropping its composition.
            picture(url)
                .frame(width: Layout.width, height: Layout.height)
                .blur(radius: 36)
                .saturation(1.25)
                .colorMultiply(Color(white: 0.85))
                .scaleEffect(1.2)
                .frame(width: Layout.width, height: Layout.height)
                .clipped()
            scrim
            if let width = metrics.posterWidth, let height = metrics.posterHeight {
                // The art itself, whole, its edge and shadow held back with it.
                picture(url, fill: false, holds: false)
                    .frame(width: Double(width), height: Double(height))
                    .overlay { Rectangle().strokeBorder(Self.posterEdge, lineWidth: 1) }
                    .shadow(color: Self.posterShadow, radius: 30, y: 24)
                    .opacity(revealed ? 1 : 0)
                    .position(
                        x: Layout.width - Layout.padding - Double(width) / 2,
                        y: Layout.height / 2)
            }
        case nil:
            EmptyView()
        }
    }

    /// Legibility over a photo: bottom-heavy, over a brand-accent wash from
    /// the leading edge.
    private var scrim: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: accent.opacity(0.34), location: 0),
                    .init(color: accent.opacity(0), location: 0.58),
                ],
                startPoint: .leading, endPoint: .trailing)
            LinearGradient(
                stops: [
                    .init(color: Self.scrimInk.opacity(0.94), location: 0),
                    .init(color: Self.scrimInk.opacity(0.82), location: 0.32),
                    .init(color: Self.scrimInk.opacity(0.5), location: 0.6),
                    .init(color: Self.scrimInk.opacity(0.28), location: 1),
                ],
                startPoint: .bottom, endPoint: .top)
        }
        .frame(width: Layout.width, height: Layout.height)
    }

    /// The brand bar across the top, with a hairline in the surface's own
    /// text colour so a washed-out gradient still shows.
    private var accentBar: some View {
        Rectangle()
            .fill(brandGradient(width: Layout.width, height: 12))
            .overlay(alignment: .bottom) {
                text.opacity(0.14).frame(height: 1)
            }
            .frame(width: Layout.width, height: 12)
    }

    private func header(_ metrics: Layout.Metrics) -> some View {
        HStack(spacing: 24) {
            logo
            Text(content.businessName)
                .font(theme.bodyFont(size: 30, weight: .semibold))
                .tracking(0.3)
                .lineLimit(1)
                .opacity(0.72)
        }
        .frame(height: 72)
    }

    private var logo: some View {
        let shape = RoundedRectangle(cornerRadius: logoRadius, style: .continuous)
        return ZStack {
            if let url = content.iconURL, !failed.contains(url) {
                picture(url)
            } else {
                brandGradient(width: 72, height: 72)
                Text(content.initial)
                    .font(theme.bodyFont(size: 36, weight: .bold))
                    .foregroundStyle(initialInk)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(shape)
        .overlay { shape.strokeBorder(text.opacity(0.12), lineWidth: 1) }
    }

    /// The headline and the when and where under it: centred in the band
    /// left over, or low over a cover, where the scrim is darkest.
    private func lede(_ metrics: Layout.Metrics) -> some View {
        let isCover = if case .cover = content.art { true } else { false }
        let isPoster = metrics.posterWidth != nil
        return VStack(alignment: .leading, spacing: Layout.titleMetaGap) {
            Text(content.title)
                .font(theme.headingFont(size: Double(metrics.titleSize), weight: headingWeight))
                .tracking(-0.02 * Double(metrics.titleSize))
                .lineHeight(.exact(points: Double(metrics.titleSize) * Layout.headingLineHeight))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                if !metrics.whenLine.isEmpty {
                    Text(metrics.whenLine)
                        .font(theme.bodyFont(size: Double(metrics.whenSize), weight: .semibold))
                        .tracking(-0.01 * Double(metrics.whenSize))
                        .lineLimit(1)
                }
                if !content.locationLine.isEmpty {
                    Text(content.locationLine)
                        .font(theme.bodyFont(size: 30, weight: .medium))
                        .lineLimit(1)
                        .opacity(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isCover && !isPoster ? .bottomLeading : .leading)
        .padding(.top, Layout.ledePaddingTop)
        .padding(.bottom, isPoster ? 0 : isCover ? 28 : Layout.ledePaddingBottom)
    }

    private func bottom(_ metrics: Layout.Metrics) -> some View {
        VStack(alignment: .leading, spacing: Layout.instructorGap) {
            if !content.instructors.isEmpty {
                instructors(metrics)
            }
            HStack(spacing: 24) {
                if let url = metrics.footerURL {
                    Text(url)
                        .font(theme.bodyFont(size: Double(metrics.footerURLSize), weight: .medium))
                        .tracking(-0.01 * Double(metrics.footerURLSize))
                        .lineLimit(1)
                        .opacity(0.62)
                }
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    SessionsLanesMark(size: 40, animated: false)
                    Text(verbatim: "Sessions")
                        .font(theme.bodyFont(size: 24, weight: .semibold))
                        .opacity(0.62)
                }
                .fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func instructors(_ metrics: Layout.Metrics) -> some View {
        let shown = content.instructors.prefix(Layout.maxInstructorAvatars)
        let overflow = content.instructors.count - shown.count
        return HStack(spacing: 20) {
            HStack(spacing: -16) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, instructor in
                    avatar {
                        if let url = instructor.avatarURL, !failed.contains(url) {
                            picture(url)
                        } else {
                            brandGradient(width: 64, height: 64)
                            Text(instructor.initial)
                                .font(theme.bodyFont(size: 26, weight: .bold))
                                .foregroundStyle(initialInk)
                        }
                    }
                }
                if overflow > 0 {
                    avatar {
                        moreFill
                        Text(verbatim: "+\(overflow)")
                            .font(theme.bodyFont(size: 24, weight: .bold))
                            .foregroundStyle(moreInk)
                    }
                }
            }
            .fixedSize()
            Text(metrics.instructorNames)
                .font(theme.bodyFont(size: Double(metrics.instructorNamesSize)))
                .lineLimit(1)
        }
        .frame(height: Layout.instructorHeight)
    }

    /// A 64-unit disc, ringed in the surface colour so the stack reads as one.
    private func avatar<Face: View>(@ViewBuilder _ face: () -> Face) -> some View {
        ZStack { face() }
            .frame(width: 64, height: 64)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(surface, lineWidth: 3) }
    }

    /// One of the card's pictures, held back until they have all loaded.
    private func picture(_ url: URL, fill: Bool = true, holds: Bool = true) -> some View {
        Color.clear
            .overlay {
                if let image = pictures[url] {
                    if fill {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(uiImage: image).resizable()
                    }
                }
            }
            .clipped()
            .opacity(!holds || revealed ? 1 : 0)
    }

    // MARK: Loading

    private func loadPictures() async {
        let missing = content.imageURLs.filter { pictures[$0] == nil }
        guard !missing.isEmpty else {
            revealed = true
            return
        }
        // A new card holds its pictures back like the first.
        revealed = false
        // Brings the pictures in together: when the last has loaded, or at
        // the wait's end, after which each shows as it arrives.
        let reveal = { @MainActor in
            guard !revealed else { return }
            if reduceMotion {
                revealed = true
            } else {
                withAnimation(.easeOut(duration: 0.16)) { revealed = true }
            }
        }
        let timer = Task { @MainActor in
            try? await Task.sleep(for: Self.maxPictureWait)
            if !Task.isCancelled { reveal() }
        }
        defer { timer.cancel() }
        await withTaskGroup(of: (URL, UIImage?).self) { group in
            for url in Set(missing) {
                let load = SessionsLinkCardPictures.load(url)
                group.addTask { (url, await load.value) }
            }
            for await (url, image) in group {
                if let image {
                    pictures[url] = image
                } else {
                    failed.insert(url)
                }
            }
        }
        guard !Task.isCancelled else { return }
        reveal()
    }

    // MARK: Fixed colours

    // The only literals the web card itself writes, never brand values: the
    // surface it restates over a photo (`#fff` on `#0d0d10`), its scrim's
    // ink, and the poster's hairline edge and shadow.
    private static let overArtText = Color.white
    private static let overArtSurface = Color(red: 13 / 255, green: 13 / 255, blue: 16 / 255)
    private static let scrimInk = Color(red: 8 / 255, green: 8 / 255, blue: 10 / 255)
    private static let posterEdge = Color.white.opacity(0.14)
    private static let posterShadow = Color.black.opacity(0.55)

    /// CSS `color-mix(in srgb, from, to)`: the two colours' halfway point.
    static func midpoint(_ from: String, _ to: String) -> Color? {
        func rgb(_ hex: String) -> (Double, Double, Double)? {
            let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return nil }
            return (Double((value >> 16) & 0xff) / 255, Double((value >> 8) & 0xff) / 255, Double(value & 0xff) / 255)
        }
        guard let a = rgb(from), let b = rgb(to) else { return nil }
        return Color(red: (a.0 + b.0) / 2, green: (a.1 + b.1) / 2, blue: (a.2 + b.2) / 2)
    }

    /// CSS `linear-gradient(<angle>deg, …)` over a `width`×`height` box:
    /// 0deg points up, angles turn clockwise, and the gradient line is long
    /// enough that the corners land on its first and last stop.
    static func cssGradientPoints(angle: Double, width: Double, height: Double) -> (UnitPoint, UnitPoint) {
        let radians = angle * .pi / 180
        let dx = sin(radians)
        let dy = -cos(radians)
        let half = (abs(width * dx) + abs(height * dy)) / 2
        return (
            UnitPoint(x: 0.5 - dx * half / width, y: 0.5 - dy * half / height),
            UnitPoint(x: 0.5 + dx * half / width, y: 0.5 + dy * half / height)
        )
    }
}

/// The card's decoded pictures, kept so a card drawn after
/// ``SessionsLinkCard/prefetch(_:)`` paints them in its first frame. A
/// picture already being fetched is awaited, never fetched twice.
@MainActor
enum SessionsLinkCardPictures {
    private static let cache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 40
        return cache
    }()

    private static var inFlight: [URL: Task<UIImage?, Never>] = [:]

    static func cached(_ urls: [URL]) -> [URL: UIImage] {
        var found: [URL: UIImage] = [:]
        for url in urls {
            if let image = cache.object(forKey: url as NSURL) { found[url] = image }
        }
        return found
    }

    static func prefetch(_ urls: [URL]) {
        for url in urls { _ = load(url) }
    }

    /// The picture at `url`: kept, already on its way, or fetched now
    /// through the shared session (and its URL cache) and decoded off the
    /// main actor (raster, or an SVG logo rasterised).
    static func load(_ url: URL) -> Task<UIImage?, Never> {
        if let image = cache.object(forKey: url as NSURL) { return Task { image } }
        if let task = inFlight[url] { return task }
        let task = Task { @MainActor () -> UIImage? in
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let image = await RemoteImageLoader.load(url, pixelSize: 480, scale: 2) else { return nil }
                // Decoded now rather than on the first frame that draws it.
                return await image.byPreparingForDisplay() ?? image
            }.value
            if let image { cache.setObject(image, forKey: url as NSURL) }
            inFlight[url] = nil
            return image
        }
        inFlight[url] = task
        return task
    }
}
#endif
