import SwiftUI
import SessionsDesignSystem
import SessionsVerticals
#if canImport(UIKit)
import UIKit
#endif

/// A Linktree-style grid of external link tiles, optionally followed by the
/// business's social links. Mirrors the web links-grid block (including its
/// polish: no grey backdrop behind the auto-derived glyph, larger icon).
struct LinksGridView: View {
    let config: LinksGridBlockConfig
    let context: HomeContext
    let onOpenURL: @MainActor (URL) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: SessionsSpacing.md),
        GridItem(.flexible(), spacing: SessionsSpacing.md),
    ]

    private var socialTiles: [SocialLink] {
        config.showSocialLinks ? context.socialLinks : []
    }

    var body: some View {
        if !config.items.isEmpty || !socialTiles.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title ?? context.strings.linksTitle)
                    .padding(.horizontal, SessionsSpacing.lg)
                LazyVGrid(columns: columns, spacing: SessionsSpacing.md) {
                    ForEach(config.items) { item in
                        LinkTile(item: item, context: context, onOpenURL: onOpenURL)
                    }
                    ForEach(socialTiles) { link in
                        SocialTile(link: link, onOpenURL: onOpenURL)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
            }
        }
    }
}

private struct LinkTile: View {
    @Environment(\.brandTheme) private var brand
    let item: LinkGridItem
    let context: HomeContext
    let onOpenURL: @MainActor (URL) -> Void

    var body: some View {
        Button {
            if let url = HomeAssetURL.resolve(item.url, base: context.assetBaseURL) {
                onOpenURL(url)
            }
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                glyph
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.heading)
                        .font(SessionsTypography.rowTitleStrong)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let subheading = item.subheading, !subheading.isEmpty {
                        Text(subheading)
                            .font(SessionsTypography.caption)
                            .foregroundStyle(Color.sessionsSubduedText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .sessionsCardSurface(padding: SessionsSpacing.md)
        }
        .buttonStyle(.plain)
        .modifier(LinkTileMenu(url: HomeAssetURL.resolve(item.url, base: context.assetBaseURL), title: item.heading, onOpenURL: onOpenURL))
    }

    @ViewBuilder
    private var glyph: some View {
        if let iconURL = item.icon?.url {
            RemoteImage(path: iconURL, base: context.assetBaseURL, thumbHash: item.icon?.thumbhash)
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
        } else {
            Image(systemName: "link")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(brand.accentTextColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SocialTile: View {
    @Environment(\.brandTheme) private var brand
    let link: SocialLink
    let onOpenURL: @MainActor (URL) -> Void

    var body: some View {
        Button {
            onOpenURL(link.url)
        } label: {
            HStack(spacing: SessionsSpacing.md) {
                Image(systemName: HomeSocialPlatform.symbol(for: link.platform))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(brand.accentTextColor)
                    .frame(width: 40, height: 40)
                Text(link.label)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .sessionsCardSurface(padding: SessionsSpacing.md)
        }
        .buttonStyle(.plain)
    }
}

/// A link tile held: the tile lifted, with Open (its tap), Copy link and
/// Share — what a link offers anywhere on the phone.
private struct LinkTileMenu: ViewModifier {
    let url: URL?
    let title: String
    let onOpenURL: @MainActor (URL) -> Void

    @Environment(\.brandTheme) private var brand

    func body(content: Content) -> some View {
        if let url {
            content
                #if !os(macOS)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
                #endif
                .contextMenu {
                    Button { onOpenURL(url) } label: {
                        Label(L10n.string("links.peek.open"), systemImage: "arrow.up.forward.app")
                    }
                    Section {
                        Button {
                            #if canImport(UIKit)
                            UIPasteboard.general.url = url
                            #endif
                            ToastCenter.shared.show(.success(SessionsLinkShareWays.linkCopied))
                        } label: {
                            Label(L10n.string("links.peek.copyLink"), systemImage: "link")
                        }
                        ShareLink(item: url, subject: Text(title)) {
                            Label(SessionsLinkShareWays.actionLabel, systemImage: "square.and.arrow.up")
                        }
                    }
                }
        } else {
            content
        }
    }
}
