import SwiftUI
import SessionsDesignSystem
import SessionsVerticals

/// A business's home page while it first loads, the same in both buyer apps:
/// the profile header as it will land — the cover's band at its real height
/// (the photo's ThumbHash blur in it, else the brand's gradient), the mark
/// riding over its foot, the name, lines and buttons under it — then the
/// schedule slot's "Up next" heading over its day card, in the blocks' own
/// gutter and gap. Whatever `preview` knows draws for real (a saved page
/// knows everything; a list row its name, mark and cover); the rest draws as
/// skeleton bars in the brand's ink, so nothing moves when the page lands.
///
/// `barInset` is the status bar and navigation bar's height, which the
/// cover runs up under, as the loaded one does (`HomeBlocksView.heroIdentity`).
public struct HomePageSkeleton: View {
    @Environment(\.brandTheme) private var brand
    @Environment(\.sessionsAssetOrigin) private var assetOrigin
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private let preview: BusinessPagePreview?
    private let barInset: CGFloat
    private let assetBaseURL: URL?

    public init(preview: BusinessPagePreview? = nil, barInset: CGFloat = 0, assetBaseURL: URL? = nil) {
        self.preview = preview
        self.barInset = barInset
        self.assetBaseURL = assetBaseURL
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.xl) {
            VStack(alignment: .leading, spacing: 0) {
                // The photo goes in an overlay of a box sized by the page: a
                // `.fill` photo's natural width is wider than the screen, and
                // as the box itself it widened the whole skeleton once it
                // loaded, pushing the header off the leading edge.
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: HeroBlockView.profileCoverHeight(hasMedia: preview?.cover != nil, barInset: barInset))
                    .overlay { cover }
                    .clipped()
                header
                    .padding(.top, -HeroBlockView.profileMarkSize / 2)
                    .padding(.horizontal, SessionsSpacing.lg)
            }
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                SkeletonText(characters: 8, font: SessionsTypography.sectionTitle)
                VStack(alignment: .leading, spacing: SessionsSpacing.sm) {
                    SkeletonText(characters: 14, font: SessionsTypography.rowSubtitle)
                    ScheduleSkeleton.dayList(rows: 3)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
        }
        .padding(.bottom, SessionsSpacing.xl)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("home.loading"))
    }

    // MARK: Cover

    @ViewBuilder
    private var cover: some View {
        if let image = preview?.cover, let base = assetBaseURL ?? assetOrigin {
            // The ThumbHash paints at once; the photo itself, when it's
            // already in the image cache, a moment later.
            RemoteImage(path: image.url, base: base, thumbHash: image.thumbhash, contentMode: .fill)
        } else if preview?.cover != nil {
            SkeletonView(cornerRadius: \.xs)
        } else if preview != nil {
            BrandGradient()
        } else {
            SkeletonView(cornerRadius: \.xs)
        }
    }

    // MARK: Header

    /// The loaded header's own stack (`HeroBlockView`'s profile header):
    /// the same sizes and gaps, so the real one lands on top of it.
    private var header: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            VStack(alignment: .leading, spacing: SessionsSpacing.xs + 2) {
                mark
                if let name = preview?.name, !name.isEmpty {
                    Text(name)
                        .brandHeadingFont(.system(.title, design: .rounded, weight: .bold), style: .title, weight: .bold)
                        .tracking(-0.5)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                } else {
                    SkeletonText(characters: 14, font: .title.weight(.bold))
                }
            }
            if let preview, preview.knowsText {
                if let tagline = preview.tagline {
                    Text(tagline)
                        .brandHeadingFont(.system(.title3, design: .rounded, weight: .semibold), style: .title3, weight: .semibold)
                }
                if let subheadline = preview.subheadline {
                    Text(subheadline)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
                if !preview.ctas.isEmpty {
                    // The loaded header's geometry: one full-width column on
                    // a phone, a row wider.
                    let stacks = HeroBlockView.stacksCtas(horizontal: horizontalSizeClass, vertical: verticalSizeClass)
                    let layout = stacks
                        ? AnyLayout(VStackLayout(spacing: SessionsSpacing.sm))
                        : AnyLayout(HStackLayout(spacing: SessionsSpacing.sm))
                    layout {
                        ForEach(Array(preview.ctas.prefix(3).enumerated()), id: \.offset) { _, cta in
                            ctaPlaceholder(cta.label, primary: cta.primary, fill: stacks)
                        }
                    }
                    .padding(.top, SessionsSpacing.xs)
                    // Inert placeholders: read once, when the real buttons land.
                    .accessibilityHidden(true)
                }
            } else {
                SkeletonText(characters: 34, font: SessionsTypography.rowSubtitle, lines: 2)
            }
        }
    }

    @ViewBuilder
    private var mark: some View {
        let size = HeroBlockView.profileMarkSize
        let shape = RoundedRectangle(
            cornerRadius: Avatar.roundedCornerRadius(size: size, radii: brand.radii),
            style: .continuous
        )
        Group {
            if let preview {
                Avatar(
                    name: preview.name,
                    url: preview.iconURL,
                    thumbHash: preview.iconThumbHash,
                    size: size,
                    rounded: true,
                    brandFill: true
                )
            } else {
                SkeletonView(cornerRadius: \.xs)
                    .frame(width: size, height: size)
                    .clipShape(shape)
            }
        }
        .overlay { shape.strokeBorder(brand.surfaceSecondaryBackground, lineWidth: 4) }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
    }

    /// A call to action as it will draw, dimmed until the page can act on it.
    private func ctaPlaceholder(_ label: String, primary: Bool, fill: Bool) -> some View {
        Text(label)
            .font(SessionsTypography.rowTitleStrong)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: fill ? .infinity : nil)
            .foregroundStyle(primary ? brand.accentOnColor : Color.primary)
            .padding(.vertical, SessionsSpacing.sm + 2)
            .padding(.horizontal, SessionsSpacing.lg)
            .frame(minHeight: HeroBlockView.ctaMinHeight)
            .background(brand.radii.roundShape.fill(primary ? AnyShapeStyle(brand.accentColor) : AnyShapeStyle(.ultraThinMaterial)))
            .overlay {
                if !primary {
                    brand.radii.roundShape.stroke(Color.primary.opacity(0.5), lineWidth: 1)
                }
            }
            .opacity(0.6)
    }
}

public extension BusinessPagePreview {
    /// Everything a loaded page shows of its header, for the next open's
    /// skeleton: its opening hero's cover (a video's poster), headline,
    /// secondary line and calls to action, with the business's mark.
    static func page(
        blocks: [HomePageBlock],
        context: HomeContext,
        iconURL: URL?,
        iconThumbHash: String? = nil
    ) -> BusinessPagePreview {
        let hero = blocks.first { $0.visible }.flatMap { $0.kind == .hero ? $0.hero : nil }
        let image: HomeBlockImage? = switch hero?.background.kind {
        case .image: hero?.background.image
        case .video: hero?.background.video?.poster
        default: nil
        }
        let headline = hero?.headline?.trimmingCharacters(in: .whitespacesAndNewlines)
        let tagline = headline.flatMap {
            PublicLocationPages.repeatsName($0, name: context.businessName) ? nil : $0
        }
        let subheadline = hero?.subheadline.flatMap { $0.isEmpty ? nil : $0 }
            ?? context.primaryLocationName.flatMap {
                PublicLocationPages.repeatsName($0, name: context.businessName) ? nil : $0
            }
        return BusinessPagePreview(
            name: context.businessName,
            iconURL: iconURL,
            iconThumbHash: iconThumbHash,
            cover: image.map { .init(url: $0.url, thumbhash: $0.thumbhash) },
            tagline: tagline,
            subheadline: subheadline,
            ctas: {
                let shown = Array((hero?.ctas ?? []).prefix(3))
                let strong = shown.strongIndex
                return shown.enumerated().map { .init(label: $1.label, primary: $0 == strong) }
            }(),
            knowsText: true
        )
    }
}
