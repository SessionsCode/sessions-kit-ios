import SwiftUI
import SessionsDesignSystem

#if canImport(AVKit)
import AVKit
#endif

/// The hero block: a gradient / image / looping-video backdrop with a darkening
/// scrim, 3×3-aligned headline + subheadline, and up to three CTAs. Mirrors the
/// web `Hero()` renderer.
struct HeroBlockView: View {
    @Environment(\.brandTheme) private var brand
    let config: HeroBlockConfig?
    let context: HomeContext
    let actions: HomeBlockActions
    /// The host's place switcher, drawn as the hero's secondary line given
    /// whether the hero's text is dark ("● Downtown ⌄  100 Harbour St").
    var placeSwitcher: ((Bool) -> AnyView)? = nil
    /// The chosen location's street, after the switcher on its line.
    var placeStreet: String? = nil
    /// The host's control for the hero's top-trailing corner (Go's heart),
    /// given whether the hero's text is dark.
    var corner: ((Bool) -> AnyView)? = nil
    /// How far the hero runs up under the navigation bar: the top safe-area
    /// inset where it is the page's first block, else 0.
    @State private var topInset: CGFloat = 0

    private var textIsDark: Bool { config?.resolvedTextIsDark ?? false }
    private var foreground: Color { textIsDark ? .black : .white }
    private var foregroundSubdued: Color { foreground.opacity(0.82) }

    var body: some View {
        content
            .padding(SessionsSpacing.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: contentAlignment)
            .frame(minHeight: minHeight)
            .overlay(alignment: .topTrailing) {
                if let corner {
                    // The host places it clear of any bars over the cover
                    // (it knows their height; the hero, under them, doesn't).
                    corner(textIsDark)
                        .padding(SessionsSpacing.sm)
                }
            }
            // Behind the content, not beside it in a stack: a `.fill` photo's
            // natural width is wider than the screen, and as a stack child it
            // widened the whole hero once it loaded, so the headline and CTAs
            // laid out past both edges and were clipped. A background takes the
            // content's size instead.
            // Measured before the backdrop ignores it: non-zero only where
            // the hero touches the top edge, under the navigation bar.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
            .background {
                ZStack(alignment: .top) {
                    backdrop
                    scrim
                    topShade
                }
                // Clipped here rather than on the hero, so the backdrop can
                // run up under the navigation bar (as the web's band runs
                // under its header) while a `.fill` photo still can't spill
                // past the sides.
                .clipped()
                .ignoresSafeArea(.container, edges: .top)
            }
    }

    /// Image/video backdrops get a tall, cinematic hero; a gradient-only
    /// default hero stays compact so it doesn't read as empty colour.
    private var minHeight: CGFloat {
        switch config?.background.kind {
        case .image, .video: return 440
        default: return 260
        }
    }

    // MARK: Backdrop

    @ViewBuilder
    private var backdrop: some View {
        switch config?.background.kind {
        case .image:
            RemoteImage(
                path: config?.background.image?.url,
                base: context.assetBaseURL,
                thumbHash: config?.background.image?.thumbhash,
                contentMode: .fill
            )
        case .video:
            HeroVideoBackdrop(video: config?.background.video, base: context.assetBaseURL)
        default:
            BrandGradient()
        }
    }

    /// A dark wash under light text, a light one under dark text.
    private var scrimColor: Color { textIsDark ? .white : .black }

    /// Weighted to the foot, where the bottom-aligned text sits: full
    /// strength under the calls to action, still most of it at the headline,
    /// then easing out so the photo's upper half reads. The web's `HeroScrim`.
    @ViewBuilder
    private var scrim: some View {
        let level = config?.scrim ?? .none
        let hasMedia = config?.background.kind == .image || config?.background.kind == .video
        if hasMedia, let strength = scrimOpacity(level) {
            LinearGradient(
                stops: [
                    .init(color: scrimColor.opacity(strength * 0.15), location: 0),
                    .init(color: scrimColor.opacity(strength * 0.35), location: 0.38),
                    .init(color: scrimColor.opacity(strength * 0.8), location: 0.7),
                    .init(color: scrimColor.opacity(strength), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func scrimOpacity(_ level: HeroBlockConfig.ScrimLevel) -> Double? {
        switch level {
        case .none, .unknown: return nil
        case .light: return 0.4
        case .medium: return 0.62
        case .heavy: return 0.8
        }
    }

    /// Behind the navigation bar, where the hero runs up under it: the top
    /// strip darkened (lightened under dark text) and blurred, both easing
    /// out a little below the bar, so the bar rests on the page's own
    /// surface rather than on the photo's brightest detail. The web's
    /// `HeroTopShade`.
    @ViewBuilder
    private var topShade: some View {
        if topInset > 0 {
            let fade = LinearGradient(
                stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.4),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(fade)
                LinearGradient(
                    stops: [
                        .init(color: scrimColor.opacity(0.55), location: 0),
                        .init(color: scrimColor.opacity(0.25), location: 0.55),
                        .init(color: scrimColor.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: topInset + 48)
            .environment(\.colorScheme, textIsDark ? .light : .dark)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: Content

    /// `wash` / `panel` from the config — the local backdrop behind the text,
    /// which is what carries legibility over a busy photo (the band scrim
    /// alone is too diffuse). Mirrors the web `data-text-backdrop` styles.
    private var textBackdrop: HeroBlockConfig.TextBackdrop {
        config?.resolvedTextBackdrop ?? .none
    }

    /// Dark plate under light text, light plate under dark text — same flip as
    /// the scrim.
    private var plateColor: Color { textIsDark ? .white : .black }

    private var content: some View {
        VStack(alignment: horizontalTextAlignment, spacing: SessionsSpacing.md) {
            Text(headline)
                // Sized to sit on a photo with its secondary line and calls
                // to action as one compact block (the web's `HeroHeading`):
                // the title style, 28 pt by default, growing with Dynamic
                // Type, so it never drops below the subheadline.
                // In the brand's own heading font where it has one, as the
                // web's hero draws it.
                .brandHeadingFont(.system(.title, design: .rounded, weight: .bold), style: .title, weight: .bold)
                .tracking(-0.4)
                .foregroundStyle(foreground)
                .shadow(color: .black.opacity(textIsDark ? 0 : 0.25), radius: 8, y: 2)
            if let placeSwitcher {
                // A page with places to switch between: the secondary line
                // names the place (the switcher, with its colour dot) and,
                // for one location, its street. An operator's subheadline
                // still leads, above it.
                if let subheadline = config?.subheadline, !subheadline.isEmpty {
                    subheadlineText(subheadline)
                }
                placeLine(placeSwitcher(textIsDark))
            } else if let subheadline, !subheadline.isEmpty {
                subheadlineText(subheadline)
            }
            if let ctas = config?.ctas, !ctas.isEmpty {
                ctaRow(ctas)
                    .padding(.top, SessionsSpacing.xs)
            }
        }
        .multilineTextAlignment(textMultiline)
        .frame(maxWidth: 520, alignment: contentAlignment)
        .padding(textBackdrop == .panel ? SessionsSpacing.md : 0)
        .background(alignment: .center) {
            switch textBackdrop {
            case .wash:
                // A soft feathered darkening that bleeds past the text, so the
                // falloff never lands on the glyphs.
                RadialGradient(
                    colors: [
                        plateColor.opacity(0.55),
                        plateColor.opacity(0.42),
                        plateColor.opacity(0),
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: 320
                )
                .padding(-SessionsSpacing.xl)
                .allowsHitTesting(false)
            case .panel:
                RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                            .fill(plateColor.opacity(0.28))
                    }
                    .allowsHitTesting(false)
            case .none, .unknown:
                EmptyView()
            }
        }
    }

    private func subheadlineText(_ text: String) -> some View {
        Text(text)
            .font(SessionsTypography.rowSubtitle)
            .foregroundStyle(foregroundSubdued)
            .shadow(color: .black.opacity(textIsDark ? 0 : 0.2), radius: 6, y: 1)
    }

    /// "● Downtown ⌄  100 Harbour St": the switcher, then the street in
    /// plain text, on one line while it fits (the street gives way first).
    private func placeLine(_ switcher: AnyView) -> some View {
        // Close, so the pair reads as one line: about 10 pt of visible space
        // after the chevron. The switcher's touch target reaches past its edge.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            switcher
                .layoutPriority(1)
            if let placeStreet {
                Text(placeStreet)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(foregroundSubdued)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .shadow(color: .black.opacity(textIsDark ? 0 : 0.2), radius: 6, y: 1)
                    .contentTransition(.opacity)
            }
        }
    }

    private var headline: String {
        let value = config?.headline
        if let value, !value.isEmpty { return value }
        return context.businessName
    }

    private var subheadline: String? {
        if let value = config?.subheadline { return value.isEmpty ? nil : value }
        return context.primaryLocationName
    }

    /// Side by side while they fit; stacked when they don't (long labels,
    /// accessibility text sizes) rather than truncating each to "Boo…".
    private func ctaRow(_ ctas: [HeroCta]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: SessionsSpacing.sm) {
                ctaButtons(ctas)
            }
            VStack(alignment: horizontalTextAlignment, spacing: SessionsSpacing.sm) {
                ctaButtons(ctas)
            }
        }
    }

    private func ctaButtons(_ ctas: [HeroCta]) -> some View {
        ForEach(ctas.prefix(3)) { cta in
            Button {
                actions.onCta(cta)
            } label: {
                Text(cta.label)
                    .font(SessionsTypography.rowTitleStrong)
                    .lineLimit(1)
            }
            .buttonStyle(HeroCtaButtonStyle(variant: cta.variant, textIsDark: textIsDark))
        }
    }

    // MARK: Alignment

    private var contentAlignment: Alignment {
        let x = config?.align.x ?? .leading
        let y = config?.align.y ?? .bottom
        let horizontal: HorizontalAlignment = x == .leading ? .leading : x == .center ? .center : .trailing
        let vertical: VerticalAlignment = y == .top ? .top : y == .middle ? .center : .bottom
        return Alignment(horizontal: horizontal, vertical: vertical)
    }

    private var horizontalTextAlignment: HorizontalAlignment {
        switch config?.align.x ?? .leading {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }

    private var textMultiline: TextAlignment {
        switch config?.align.x ?? .leading {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }
}

// MARK: - Hero CTA button style

/// Hero CTAs sit over arbitrary backdrops, so primary is a solid accent chip and
/// secondary is a translucent glass chip that stays legible on photo/video.
private struct HeroCtaButtonStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand
    let variant: HeroCta.Variant
    let textIsDark: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .padding(.vertical, SessionsSpacing.sm + 2)
            .padding(.horizontal, SessionsSpacing.lg)
            .background(background)
            .clipShape(brand.radii.roundShape)
            .overlay {
                if variant == .secondary {
                    brand.radii.roundShape.stroke(strokeColor, lineWidth: 1)
                }
            }
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch variant {
        case .primary: return brand.accentOnColor
        default: return textIsDark ? .black : .white
        }
    }

    @ViewBuilder
    private var background: some View {
        switch variant {
        case .primary:
            brand.radii.roundShape.fill(brand.accentColor)
        default:
            brand.radii.roundShape.fill(.ultraThinMaterial)
        }
    }

    private var strokeColor: Color {
        (textIsDark ? Color.black : Color.white).opacity(0.5)
    }
}

// MARK: - Looping video backdrop

/// A muted, looping, aspect-fill video backdrop with the poster underneath as an
/// instant placeholder / fallback. On platforms without UIKit (macOS test
/// builds) it degrades to the poster still.
private struct HeroVideoBackdrop: View {
    let video: HomeBlockVideo?
    let base: URL

    var body: some View {
        ZStack {
            RemoteImage(
                path: video?.poster?.url,
                base: base,
                thumbHash: video?.poster?.thumbhash,
                contentMode: .fill
            )
            #if canImport(UIKit) && canImport(AVKit)
            if let url = HomeAssetURL.resolve(video?.url, base: base) {
                LoopingVideoView(url: url)
            }
            #endif
        }
    }
}

#if canImport(UIKit) && canImport(AVKit)
import UIKit

/// UIView-backed looping player: muted, aspect-fill, auto-restarting. Rendered
/// once and left alone, so a scrolling parent never re-inits the player.
private struct LoopingVideoView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> LoopingPlayerUIView {
        LoopingPlayerUIView(url: url)
    }

    func updateUIView(_ uiView: LoopingPlayerUIView, context: Context) {}

    static func dismantleUIView(_ uiView: LoopingPlayerUIView, coordinator: Coordinator) {
        uiView.teardown()
    }
}

private final class LoopingPlayerUIView: UIView {
    private var looper: AVPlayerLooper?
    private let queuePlayer = AVQueuePlayer()

    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    init(url: URL) {
        super.init(frame: .zero)
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .advance
        playerLayer.player = queuePlayer
        playerLayer.videoGravity = .resizeAspectFill
        queuePlayer.play()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func teardown() {
        queuePlayer.pause()
        looper?.disableLooping()
        looper = nil
    }
}
#endif
