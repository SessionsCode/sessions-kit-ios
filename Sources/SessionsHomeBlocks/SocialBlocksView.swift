import SwiftUI
import SessionsDesignSystem

// MARK: - Instagram feed

/// Recent posts from the business's connected Instagram account — square
/// tiles (a 3-up grid, or a sideways row) each linking out to its post, with
/// "Follow @user" beside the heading. The images are Sessions' own cached
/// copies, resolved server-side.
struct InstagramFeedView: View {
    let config: InstagramFeedBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: InstagramFeedBlockConfig?) -> Bool {
        !(config?.items.isEmpty ?? true)
    }

    private var title: String? {
        config.title.nonBlank ?? config.username.nonBlank.map { "@\($0)" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            HomeBlockHeading(title: title ?? "") {
                if let username = config.username.nonBlank,
                   let url = URL(string: "https://www.instagram.com/\(username)/") {
                    HomeBlockHeadingAction(label: L10n.follow(username)) { actions.onOpenURL(url) }
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            if config.layout == .row {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: SessionsSpacing.sm) {
                        ForEach(config.items) { item in
                            tile(item).frame(width: 140, height: 140)
                        }
                    }
                    .padding(.horizontal, SessionsSpacing.lg)
                }
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: SessionsSpacing.xs), count: 3),
                    spacing: SessionsSpacing.xs
                ) {
                    ForEach(config.items) { item in
                        tile(item).aspectRatio(1, contentMode: .fit)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
            }
        }
    }

    private func tile(_ item: InstagramFeedItem) -> some View {
        Button {
            if let url = URL(string: item.permalink) { actions.onOpenURL(url) }
        } label: {
            Color.clear
                .overlay {
                    RemoteImage(path: item.image.url, base: context.assetBaseURL, thumbHash: item.image.thumbhash)
                }
                .clipShape(RoundedRectangle(cornerRadius: brand.radii.nested.sm, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(item.caption.nonBlank ?? L10n.string("instagram.viewPost")))
    }
}

// MARK: - Logo strip

/// Partner / sponsor logos, contain-fit (a cropped logo is a wrong logo) on
/// neutral tiles, each optionally linking out.
struct LogoStripView: View {
    let config: LogoStripBlockConfig
    let context: HomeContext
    let actions: HomeBlockActions
    @Environment(\.brandTheme) private var brand

    nonisolated static func hasContent(_ config: LogoStripBlockConfig?) -> Bool {
        config?.items.contains { $0.image != nil } ?? false
    }

    private var items: [LogoStripItem] { config.items.filter { $0.image != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: SessionsSpacing.md) {
            if let title = config.title.nonBlank {
                HomeBlockHeading(title: title)
                    .padding(.horizontal, SessionsSpacing.lg)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: SessionsSpacing.md) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        logo(item)
                    }
                }
                .padding(.horizontal, SessionsSpacing.lg)
            }
        }
    }

    @ViewBuilder
    private func logo(_ item: LogoStripItem) -> some View {
        let image = RemoteImage(path: item.image?.url, base: context.assetBaseURL, contentMode: .fit)
            .frame(width: 112, height: 56)
            .padding(SessionsSpacing.md)
            .background(brand.surfacePrimaryBackground, in: RoundedRectangle(cornerRadius: brand.radii.nested.md, style: .continuous))
        if let raw = item.url.nonBlank, let url = URL(string: raw) {
            Button { actions.onOpenURL(url) } label: { image }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.label ?? raw))
        } else {
            image
                .accessibilityElement()
                .accessibilityLabel(Text(item.label ?? ""))
                .accessibilityHidden(item.label.nonBlank == nil)
        }
    }
}
