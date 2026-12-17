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
    /// The host's control (Go's heart): beside a profile header's mark,
    /// after its status tag, else on the cover's top-trailing corner.
    var corner: ((HeroCornerPlacement) -> AnyView)? = nil
    /// The business's mark and name, large above the headline — set on the
    /// page's opening cover only, which then also takes the scroll effects.
    var identity: HeroIdentity? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The business's nav, where the host has one: the profile header's name
    /// opens it, as the bar's pill does once the header has scrolled away.
    @Environment(\.businessNav) private var businessNav
    /// The page's nav menu, which the name opens (`businessNavTitle` hosts it).
    @Environment(\.businessNavMenuState) private var navMenu
    /// Where the name is on screen, for the menu to grow out of.
    @State private var nameFrame: CGRect = .zero
    /// How far the hero runs up under the navigation bar: the top safe-area
    /// inset where it is the page's first block, else 0.
    @State private var topInset: CGFloat = 0

    /// The page's opening cover with the business's mark and name: a
    /// profile header, the photo alone on top and the words on the page.
    private var isProfile: Bool { identity != nil }

    /// A header button's least height: a comfortable tap target (44pt, the
    /// web's 2.75rem), shared with the loading skeleton's placeholders.
    static let ctaMinHeight: CGFloat = 44

    /// Whether the header's buttons stack in one full-width column: on a
    /// phone held upright. A phone on its side (compact height) or an iPad
    /// has the width for a row, as Android's and the web's 600dp / 640px
    /// breakpoints give one.
    static func stacksCtas(horizontal: UserInterfaceSizeClass?, vertical: UserInterfaceSizeClass?) -> Bool {
        horizontal == .compact && vertical != .compact
    }

    /// On a profile header the words sit on the page itself, not the photo.
    private var textIsDark: Bool {
        isProfile ? colorScheme == .light : config?.resolvedTextIsDark ?? false
    }
    private var foreground: Color { isProfile ? .primary : textIsDark ? .black : .white }
    private var foregroundSubdued: Color { isProfile ? .secondary : foreground.opacity(0.82) }

    /// The cover stretches, drifts and fades with the scroll: only the
    /// page's opening one, and never under Reduce Motion.
    private var scrollEffects: Bool { identity != nil && !reduceMotion }

    /// The bars' foot over the cover: the host's measure where it passes
    /// one, else the hero's own top inset.
    private var barBottom: CGFloat { max(topInset, identity?.barInset ?? 0) }

    var body: some View {
        if isProfile {
            // The cover is the photo alone; the mark rides over its foot and
            // the name, lines and calls to action sit on the page below it,
            // where they read on any photo.
            VStack(alignment: .leading, spacing: 0) {
                cover(Color.clear.frame(maxWidth: .infinity).frame(height: profileCoverHeight))
                fadingContent
                    .padding(.top, -Self.profileMarkSize / 2)
                    .padding(.horizontal, SessionsSpacing.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            cover(
                fadingContent
                    .padding(SessionsSpacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: contentAlignment)
                    .frame(minHeight: minHeight)
            )
        }
    }

    /// `HeroContentScrollFade.nameTop` measures from it: keep
    /// the two in step.
    static let profileMarkSize: CGFloat = 76

    /// The profile header's photo: a wide band under the bars (a shorter
    /// one for the brand's gradient, which has nothing to show).
    private var profileCoverHeight: CGFloat {
        Self.profileCoverHeight(hasMedia: hasMedia, barInset: barBottom)
    }

    static func profileCoverHeight(hasMedia: Bool, barInset: CGFloat) -> CGFloat {
        (hasMedia ? 250 : 140) + barInset
    }

    private var fadingContent: some View {
        content
            // Under Reduce Motion the words still fade (a fade isn't motion),
            // so they never sit at full strength behind the bar's pill.
            .modifier(HeroContentScrollFade(enabled: identity != nil, fadeOnly: reduceMotion, barBottom: barBottom))
            // The bar's pill names the page once the business's name has
            // slid under the bar — not before, so the bar is never empty
            // while the name is still on screen below it.
            .onGeometryChange(for: Bool.self) { [barBottom] proxy in
                HeroContentScrollFade.nameUnderBar(proxy.frame(in: .scrollView(axis: .vertical)), barBottom: barBottom)
            } action: { underBar in
                guard let collapsed = identity?.collapsed, collapsed.wrappedValue != underBar else { return }
                collapsed.wrappedValue = underBar
            }
    }

    /// The backdrop, scrim and scroll effects behind `foreground`.
    private func cover<Foreground: View>(_ foreground: Foreground) -> some View {
        foreground
            .overlay(alignment: .topTrailing) {
                // A profile header carries it beside its mark instead.
                if let corner, !isProfile {
                    // The host places it clear of any bars over the cover
                    // (it knows their height; the hero, under them, doesn't).
                    // On the photo, so in the photo's own text colour.
                    corner(.cover(darkText: config?.resolvedTextIsDark ?? false))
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
                        .coverParallax(scrollEffects)
                    scrim
                    topShade
                }
                // Pulled down past the top, the whole cover stretches up
                // from its foot to fill the gap rather than letting the
                // page's background show above it.
                .coverStretch(scrollEffects)
                // Clipped here rather than on the hero, so the backdrop can
                // run up under the navigation bar (as the web's band runs
                // under its header) while a `.fill` photo still can't spill
                // past the sides. Open at the top, so the stretch can grow
                // up past the cover's edge.
                .clipShape(CoverClipShape())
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
        if hasMedia, !isProfile, let strength = scrimOpacity(level) {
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
        // A profile header's words sit on the page, never on the photo.
        isProfile ? .none : config?.resolvedTextBackdrop ?? .none
    }

    /// Dark plate under light text, light plate under dark text — same flip as
    /// the scrim.
    private var plateColor: Color { textIsDark ? .white : .black }

    private var content: some View {
        VStack(alignment: horizontalTextAlignment, spacing: SessionsSpacing.md) {
            if let identity {
                identityLockup(identity)
                if let tagline {
                    Text(tagline)
                        .brandHeadingFont(.system(.title3, design: .rounded, weight: .semibold), style: .title3, weight: .semibold)
                        .foregroundStyle(foreground)
                        .shadow(color: .black.opacity(textIsDark ? 0 : 0.25), radius: 8, y: 2)
                }
            } else {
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
            }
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

    /// The page's own header: the business's mark, ringed in the page's
    /// colour so it cuts out of the photo's foot, over its name at the
    /// page's largest size. With a business nav, the name opens it.
    private func identityLockup(_ identity: HeroIdentity) -> some View {
        let size = Self.profileMarkSize
        let shape = RoundedRectangle(
            cornerRadius: Avatar.roundedCornerRadius(size: size, radii: brand.radii),
            style: .continuous
        )
        return VStack(alignment: .leading, spacing: SessionsSpacing.xs + 2) {
            // The demo or test mode tag and the host's control (Go's heart)
            // sit beside the mark, level with its foot (on the page, clear
            // of the photo), as on the web.
            HStack(alignment: .bottom, spacing: SessionsSpacing.sm + 2) {
                Avatar(
                    name: context.businessName,
                    url: identity.iconURL,
                    thumbHash: identity.thumbHash,
                    size: size,
                    rounded: true,
                    brandFill: true
                )
                .overlay { shape.strokeBorder(brand.surfaceSecondaryBackground, lineWidth: 4) }
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                .accessibilityHidden(true)
                if context.statusTag != nil || corner != nil {
                    HStack(spacing: 6) {
                        if let tag = context.statusTag {
                            HeroStatusTagButton(tag: tag, clearing: context.testModeClearing, viewerIsOnTeam: context.viewerIsOnTeam)
                        }
                        corner?(.profileHeader)
                    }
                    .padding(.bottom, 4)
                }
            }
            headerName
        }
    }

    private var nameText: some View {
        Text(context.businessName)
            .brandHeadingFont(.system(.title, design: .rounded, weight: .bold), style: .title, weight: .bold)
            .tracking(-0.5)
            .lineLimit(3)
            .minimumScaleFactor(0.8)
            .foregroundStyle(foreground)
    }

    /// The name, which opens the business's nav where the host has one — so
    /// the business's other pages are a tap away from the top of its home,
    /// before the bar's pill has appeared (Go has no tabs for them).
    @ViewBuilder
    private var headerName: some View {
        if businessNav != nil, let navMenu {
            Button {
                // The name is right above the menu, so the menu skips its
                // own business row.
                navMenu.toggle(from: nameFrame, current: .home, showsBusiness: false)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: SessionsSpacing.xs + 2) {
                    nameText
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.bold))
                        .foregroundStyle(foregroundSubdued)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(L10n.string("businessNav.hint"))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { nameFrame = $0 }
        } else {
            nameText
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var hasMedia: Bool {
        config?.background.kind == .image || config?.background.kind == .video
    }

    /// With the name on the cover, the operator's own headline reads as its
    /// tagline — unless it only repeats (part of) the name: "OTTAWA" under
    /// "TREMBLE Ottawa" adds nothing (`PublicLocationPages.repeatsName`).
    private var tagline: String? {
        guard let value = config?.headline?.trimmingCharacters(in: .whitespacesAndNewlines),
              !PublicLocationPages.repeatsName(value, name: context.businessName)
        else { return nil }
        return value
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

    /// The operator's subheadline, else the location's name — left out when
    /// it only repeats the name already on screen ("TREMBLE Ottawa" again).
    private var subheadline: String? {
        if let value = config?.subheadline { return value.isEmpty ? nil : value }
        let shownName = isProfile ? context.businessName : headline
        guard let place = context.primaryLocationName,
              !PublicLocationPages.repeatsName(place, name: shownName)
        else { return nil }
        return place
    }

    /// On a phone, one column: each button the content's full width, stacked
    /// in the operator's order, lined up with the account card under the
    /// header. Wider, side by side while they fit; stacked when they don't
    /// (long labels, accessibility text sizes) rather than truncating.
    @ViewBuilder
    private func ctaRow(_ ctas: [HeroCta]) -> some View {
        let shown = Array(ctas.prefix(3))
        if Self.stacksCtas(horizontal: horizontalSizeClass, vertical: verticalSizeClass) {
            VStack(spacing: SessionsSpacing.sm) {
                ctaButtons(shown, fill: true)
            }
            .frame(maxWidth: .infinity)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SessionsSpacing.sm) {
                    ctaButtons(shown, fill: false)
                }
                VStack(alignment: horizontalTextAlignment, spacing: SessionsSpacing.sm) {
                    ctaButtons(shown, fill: false)
                }
            }
        }
    }

    private func ctaButtons(_ ctas: [HeroCta], fill: Bool) -> some View {
        let strong = ctas.strongIndex
        return ForEach(Array(ctas.enumerated()), id: \.element.id) { index, cta in
            Button {
                actions.onCta(cta)
            } label: {
                // No line limit: a long label (or an accessibility text
                // size) wraps rather than ending in "…".
                Text(cta.label)
                    .font(SessionsTypography.rowTitleStrong)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: fill ? .infinity : nil)
            }
            .buttonStyle(HeroCtaButtonStyle(strong: index == strong, textIsDark: textIsDark))
        }
    }

    // MARK: Alignment

    private var contentAlignment: Alignment {
        if isProfile { return .topLeading }
        let x = config?.align.x ?? .leading
        let y = config?.align.y ?? .bottom
        let horizontal: HorizontalAlignment = x == .leading ? .leading : x == .center ? .center : .trailing
        let vertical: VerticalAlignment = y == .top ? .top : y == .middle ? .center : .bottom
        return Alignment(horizontal: horizontal, vertical: vertical)
    }

    private var horizontalTextAlignment: HorizontalAlignment {
        if isProfile { return .leading }
        switch config?.align.x ?? .leading {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }

    private var textMultiline: TextAlignment {
        if isProfile { return .leading }
        switch config?.align.x ?? .leading {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }
}

// MARK: - Corner placement

/// Where the host's hero control (Go's favourite heart) is drawn.
public enum HeroCornerPlacement: Equatable, Sendable {
    /// On the cover's top-trailing corner, over the photo; `darkText` is
    /// whether the cover's text is dark.
    case cover(darkText: Bool)
    /// On the page beside a profile header's mark, after its status tag.
    case profileHeader

    public var isCover: Bool {
        if case .cover = self { return true }
        return false
    }
}

// MARK: - Demo / test mode tag

/// The profile header's "Example", "Sample" or "Test mode" tag: a soft pill in the
/// brand's accent with a quiet "?", opening a sheet that says what it means.
/// The web's `HeroHelpTag`.
private struct HeroStatusTagButton: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    let tag: HomeStatusTag
    let clearing: TestModeClearing
    let viewerIsOnTeam: Bool
    @State private var explains = false

    var body: some View {
        Button {
            explains = true
        } label: {
            HStack(spacing: SessionsSpacing.xs) {
                // An example or sample business's tag wears its mark, as its
                // badge does on the web.
                if let symbol = tag.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .accessibilityHidden(true)
                }
                Text(tag.label)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .lineLimit(1)
                // A mark already says what kind of tag this is; only Test
                // mode keeps the "?" that hints it explains itself.
                if tag.symbol == nil {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 15, weight: .medium))
                        .opacity(0.85)
                }
            }
            .foregroundStyle(brand.accentTextColor)
            .padding(.leading, tag.symbol != nil ? 10 : 12)
            .padding(.trailing, tag.symbol != nil ? 12 : 6)
            .frame(minHeight: 30)
            // A 12% tint all but vanishes on a near-black page; a touch more
            // keeps it reading as a pill.
            .background(brand.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12), in: Capsule())
            // A 44 pt target around the 30 pt pill, without moving it off
            // the mark's foot.
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .padding(.vertical, -7)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag.accessibilityLabel)
        .sheet(isPresented: $explains) {
            HeroStatusTagSheet(tag: tag, clearing: clearing, viewerIsOnTeam: viewerIsOnTeam)
        }
    }
}

/// What the tag means: the shared spot illustration on a soft band in the
/// brand's accent, a line saying what the tag is, then its points, each led
/// by its symbol on a soft tile — the shape of checkout's Test mode
/// explainer, and the web's `HeroHelpTag` sheet. Closed with Done.
private struct HeroStatusTagSheet: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    let tag: HomeStatusTag
    let clearing: TestModeClearing
    let viewerIsOnTeam: Bool
    /// The words' height, so the sheet rises only as far as they need.
    @State private var contentHeight: CGFloat = 420

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: SessionsSpacing.lg) {
                    ConfirmIllustration(kind: tag.illustration, accent: brand.accentColor, surface: brand.surfacePrimaryBackground)
                        .frame(height: 104)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, SessionsSpacing.md)
                        .background(
                            brand.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                        )
                    // The title as the sheet's heading rather than the bar's,
                    // where it would truncate.
                    VStack(alignment: .leading, spacing: SessionsSpacing.xs) {
                        Text(tag.title)
                            .font(SessionsTypography.sectionTitle)
                            .foregroundStyle(brand.surfacePrimaryText)
                            .accessibilityAddTraits(.isHeader)
                        Text(tag.body)
                            .font(SessionsTypography.body)
                            .foregroundStyle(brand.surfacePrimaryTextSubdued)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    ForEach(tag.points(clearing: clearing, viewerIsOnTeam: viewerIsOnTeam), id: \.text) { point in
                        HStack(alignment: .center, spacing: SessionsSpacing.md) {
                            Image(systemName: point.symbol)
                                .font(.body.weight(.medium))
                                .foregroundStyle(brand.accentTextColor)
                                .frame(width: 40, height: 40)
                                .background(
                                    brand.accentColor.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous)
                                )
                                .accessibilityHidden(true)
                            Text(point.text)
                                .font(SessionsTypography.body)
                                .foregroundStyle(brand.surfacePrimaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SessionsSpacing.xl)
                .padding(.bottom, SessionsSpacing.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(brand.surfacePrimaryBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SessionsConfirmToolbarItem(.done)
            }
        }
        // Fitted to its content under the bar (its Done), never a
        // half-empty sheet; a long translation or large text still scrolls.
        .presentationDetents([.height(contentHeight + 72), .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Cover scroll effects

// The cover's stretch and parallax are shared with the session page
// (`CoverScrollEffects` in the design system).

/// The header's words scroll with the page, solid, until they reach the
/// bar; then they fade (and soften a touch) as they pass under it, gone as
/// their foot goes under — so they never read half-hidden behind the glass,
/// and never vanish early, leaving the top of the page empty.
private struct HeroContentScrollFade: ViewModifier {
    let enabled: Bool
    /// Reduce Motion: the fade alone, without the blur.
    let fadeOnly: Bool
    /// The navigation bar's foot, in the scroll view's space.
    let barBottom: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            content.visualEffect { [barBottom, fadeOnly] content, proxy in
                let progress = Self.progress(proxy.frame(in: .scrollView(axis: .vertical)), barBottom: barBottom)
                // Eased: the part still below the bar stays readable while
                // the top goes under.
                let fade = progress * progress
                return content
                    .opacity(1 - fade)
                    .blur(radius: fadeOnly ? 0 : fade * 4)
            }
        } else {
            content
        }
    }

    /// How far the words have gone under the bar: 0 until their top reaches
    /// the bar's foot, 1 once their foot has.
    nonisolated static func progress(_ frame: CGRect, barBottom: CGFloat) -> CGFloat {
        min(max((barBottom - frame.minY) / max(frame.height, 1), 0), 1)
    }

    /// Whether the business's name (under the mark, at the top of the
    /// words) has started under the bar: the pill comes in as it goes, so
    /// its reveal is done by the time the name has gone, never after.
    nonisolated static func nameUnderBar(_ frame: CGRect, barBottom: CGFloat) -> Bool {
        frame.minY + nameTop < barBottom
    }

    /// The name's top below the words' top: the mark (76) and its gap.
    nonisolated private static let nameTop: CGFloat = 76 + 6
}

// MARK: - Hero CTA button style

/// Hero CTAs sit over arbitrary backdrops, so primary is a solid accent chip and
/// secondary is a translucent glass chip that stays legible on photo/video.
private struct HeroCtaButtonStyle: ButtonStyle {
    @Environment(\.brandTheme) private var brand
    /// The one filled button: the first the operator marked primary.
    let strong: Bool
    let textIsDark: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(strong ? brand.accentOnColor : (textIsDark ? Color.black : Color.white))
            .padding(.vertical, SessionsSpacing.sm + 2)
            .padding(.horizontal, SessionsSpacing.lg)
            .frame(minHeight: HeroBlockView.ctaMinHeight)
            .background(background)
            .clipShape(brand.radii.roundShape)
            .overlay {
                if !strong {
                    brand.radii.roundShape.stroke(strokeColor, lineWidth: 1)
                }
            }
            .contentShape(brand.radii.roundShape)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    @ViewBuilder
    private var background: some View {
        if strong {
            brand.radii.roundShape.fill(brand.accentColor)
        } else {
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

extension Array where Element == HeroCta {
    /// Which call to action draws filled: the first the operator marked
    /// primary, and only that one. Two or three filled buttons compete with
    /// each other and with the account card under them, so a later
    /// "primary" draws as a secondary. The web's `heroCtaStrongIndex`.
    var strongIndex: Int? { firstIndex { $0.variant == .primary } }
}
