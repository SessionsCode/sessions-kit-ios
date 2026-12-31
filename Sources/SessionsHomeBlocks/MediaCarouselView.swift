import SwiftUI
import SessionsDesignSystem

/// A snap carousel of operator images with per-item captions, opening a
/// full-screen paged lightbox on tap. Mirrors the web media carousel + lightbox.
struct MediaCarouselView: View {
    let config: MediaCarouselBlockConfig
    let context: HomeContext

    @State private var lightboxIndex: Int?

    private var items: [MediaCarouselItem] {
        config.items.filter { $0.image != nil }
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                HomeBlockHeading(title: config.title ?? context.strings.mediaTitle)
                    .padding(.horizontal, SessionsSpacing.lg)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: SessionsSpacing.md) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            Button {
                                lightboxIndex = index
                            } label: {
                                MediaTile(item: item, context: context)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.heading ?? item.subheading ?? "Photo")
                            // Held: the photo larger with its caption, and
                            // View (the tap's lightbox) and Share under it.
                            .sessionsPeek {
                                Button { lightboxIndex = index } label: {
                                    Label(L10n.string("media.peek.view"), systemImage: "photo")
                                }
                                if let url = HomeAssetURL.resolve(item.image?.url, base: context.assetBaseURL) {
                                    ShareLink(item: url) {
                                        Label(SessionsLinkShareWays.actionLabel, systemImage: "square.and.arrow.up")
                                    }
                                }
                            } preview: {
                                MediaPeek(item: item, context: context)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, SessionsSpacing.lg)
                }
                .scrollTargetBehavior(.viewAligned)
            }
            .modifier(LightboxPresentation(item: lightboxItem) { entry in
                MediaLightbox(items: items, startIndex: entry.index, context: context)
            })
        }
    }

    // `fullScreenCover(item:)` needs an Identifiable; wrap the index.
    private var lightboxItem: Binding<LightboxEntry?> {
        Binding(
            get: { lightboxIndex.map(LightboxEntry.init) },
            set: { lightboxIndex = $0?.index }
        )
    }
}

private struct LightboxEntry: Identifiable {
    let index: Int
    var id: Int { index }
}

/// Full-screen on iOS, sheet on macOS (where `fullScreenCover` is unavailable
/// — the module compiles cross-platform for logic tests).
private struct LightboxPresentation<Item: Identifiable, Sheet: View>: ViewModifier {
    let item: Binding<Item?>
    @ViewBuilder let sheet: (Item) -> Sheet

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(item: item, content: sheet)
        #else
        content.sheet(item: item, content: sheet)
        #endif
    }
}

/// A photo held: the whole picture at the card's width, then its heading
/// and line.
private struct MediaPeek: View {
    let item: MediaCarouselItem
    let context: HomeContext

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SessionsPeekMedia(height: 260) {
                RemoteImage(path: item.image?.url, base: context.assetBaseURL, thumbHash: item.image?.thumbhash, contentMode: .fill)
                    .frame(width: SessionsPeekCard<EmptyView>.width, height: 260)
                    .clipped()
            }
            if let heading = item.heading?.trimmingCharacters(in: .whitespacesAndNewlines), !heading.isEmpty {
                SessionsPeekCaption(title: heading, subtitle: item.subheading)
            }
        }
    }
}

private struct MediaTile: View {
    @Environment(\.brandTheme) private var brand
    let item: MediaCarouselItem
    let context: HomeContext

    var body: some View {
        RemoteImage(
            path: item.image?.url,
            base: context.assetBaseURL,
            thumbHash: item.image?.thumbhash,
            contentMode: .fill
        )
        .frame(width: 260, height: 190)
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if let heading = item.heading, !heading.isEmpty {
                Text(heading)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(SessionsSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.55)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: brand.radii.md, style: .continuous))
    }
}

// MARK: - Lightbox

private struct MediaLightbox: View {
    let items: [MediaCarouselItem]
    let startIndex: Int
    let context: HomeContext

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @AccessibilityFocusState private var closeFocused: Bool

    init(items: [MediaCarouselItem], startIndex: Int, context: HomeContext) {
        self.items = items
        self.startIndex = startIndex
        self.context = context
        _index = State(initialValue: startIndex)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    VStack(spacing: SessionsSpacing.md) {
                        RemoteImage(
                            path: item.image?.url,
                            base: context.assetBaseURL,
                            thumbHash: item.image?.thumbhash,
                            contentMode: .fit
                        )
                        .accessibilityLabel(item.heading ?? item.subheading ?? "Photo")
                        if let caption = item.heading ?? item.subheading, !caption.isEmpty {
                            Text(caption)
                                .font(SessionsTypography.rowSubtitle)
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, SessionsSpacing.lg)
                        }
                    }
                    .tag(offset)
                }
            }
            #if os(iOS)
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
            #endif
        }
        // The × top leading, where every sheet closes, named by the shared
        // "Close" string.
        .overlay(alignment: .topLeading) {
            SessionsCloseButton { dismiss() }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .environment(\.colorScheme, .dark)
                .padding(SessionsSpacing.lg)
                .accessibilityFocused($closeFocused)
        }
        .onAppear { closeFocused = true }
    }
}
